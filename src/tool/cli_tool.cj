/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.tool

import magic.core.tool.{ToolException, ToolParameter}
import magic.jsonable.TypeSchema
import magic.log.LogUtils
import magic.utils.newProcess
import std.collection.{HashMap, ArrayList}
import std.convert.*
import std.env.getWorkingDirectory
import std.process.{ProcessRedirect, SubProcess}
import std.time.DateTime
import std.core.Duration
import std.core.StringBuilder
import std.io.{InputStream, OutputStream}
import std.fs.{Path, FileInfo, exists}
import stdx.encoding.json.{JsonValue, JsonObject, JsonString, JsonArray, JsonBool, JsonInt}

public class CliTool <: NativeFuncTool {
    public static let NAME = "cli_execute"
    
    public static let DESC = """
    Execute CLI commands and capture output.
    Delegates command execution to the operating system shell.
    Returns exit code, stdout, stderr, and execution duration.
    
    Security: Commands are executed directly by the OS. Ensure proper input validation.
    Dependencies: The required command must be installed in the system PATH.
    """

    public init() {
        super(
            name: CliTool.NAME,
            description: CliTool.DESC,
            parameters: [
                ("command", "The command to execute (e.g., 'git', 'npm', 'python')", TypeSchema.Str),
                ("args", "Command arguments as JSON array string (e.g., '[\"status\", \"--short\"]')", TypeSchema.Str),
                ("cwd", "Working directory for command execution (optional, defaults to current directory)", TypeSchema.Str),
                ("env", "Additional environment variables as JSON object string (optional)", TypeSchema.Str),
                ("timeout", "Timeout in seconds (optional, default 300)", TypeSchema.Int),
                ("capture_output", "Whether to capture stdout/stderr (default true)", TypeSchema.Boolean)
            ],
            retType: TypeSchema.Str,
            examples: [
                """
                {
                  "command": "git",
                  "args": "[\"status\", \"--short\"]"
                }
                """,
                """
                {
                  "command": "npm",
                  "args": "[\"run\", \"build\"]",
                  "cwd": "/path/to/project",
                  "timeout": 600
                }
                """,
                """
                {
                  "command": "python",
                  "args": "[\"script.py\", \"--input\", \"data.json\"]",
                  "env": "{\"PYTHONPATH\": \"/custom/path\"}"
                }
                """
            ],
            extra: HashMap([
                ("filterable", "true"),
                ("terminal", "false"),
                ("compactable", "true")
            ]),
            execFn: { args: HashMap<String, JsonValue> =>
                CliTool.execute(args)
            }
        )
    }

    public static func execute(args: HashMap<String, JsonValue>): String {
        let command = extractString(args, "command")
        if (command.isEmpty()) {
            throw ToolException("Parameter 'command' is required")
        }

        let argsStr = extractString(args, "args")
        let cwd = extractString(args, "cwd")
        let envStr = extractString(args, "env")
        let timeout = extractInt(args, "timeout", 300)
        let captureOutput = extractBool(args, "capture_output", true)

        LogUtils.info("[CliTool] Executing command: ${command} with args: ${argsStr}")

        let commandArgs = parseArgsArray(argsStr)
        let envVars = parseEnvObject(envStr)

        // 同源应用地址护栏（与 browser_tool.cj 同源）：严禁用 webmcp-cli 新开/接管独立 Chrome 来操作
        // uctoo 管理后台。webmcp-cli tabs/pages open 会产生一个没有用户登录态的独立浏览器，被服务端
        // 重定向到登录页。本应用内导航必须在用户当前已登录标签页内用前端 navigate_url 完成。
        if (CliTool.isWebmcpCliAppUrlOpen(command, commandArgs)) {
            LogUtils.warn("[CliTool] Refused webmcp-cli tabs/pages open for same-origin app URL (would lose login session)")
            let resp = JsonObject()
            resp.put("success", JsonBool(false))
            resp.put("refused", JsonBool(true))
            resp.put("error", JsonString(
                "拒绝用 webmcp-cli 新开/接管独立浏览器操作 uctoo 管理后台（会丢失用户登录态、被重定向到登录页）。" +
                "请改用页面级 WebMCP 工具 navigate_url 在用户当前已登录标签页内导航，例如：" +
                "{ \"name\": \"navigate_url\", \"arguments\": { \"url\": \"/vue-pro/database/uctoo/entity\" } }。"))
            return resp.toJsonString()
        }
        // v12（2026-10-02 事故修复）：破坏性命令护栏（详见 guardDestructive 注释）。
        // 放在 wrapForWindowsShell 之前，命中即不放行——拿到 shell 就拦不住了。
        let destructiveRefusal = CliTool.guardDestructive(command, commandArgs, cwd)
        if (let Some(reason) <- destructiveRefusal) {
            LogUtils.warn("[CliTool] Refused destructive command: ${command} ${argsStr} -> ${reason}")
            let resp = JsonObject()
            resp.put("success", JsonBool(false))
            resp.put("refused", JsonBool(true))
            resp.put("error", JsonString(
                "拒绝执行破坏性命令：${reason}。这些目录/文件是 runtime 自身的运行与编译依赖，" +
                "删除后 runtime 无法启动或无法编译，必须由人工在独立终端确认后再操作。" +
                "如果确实需要清理编译产物，请只删除具体子目录（例如 target/release 下的单个包），" +
                "不要整目录递归删除。"))
            return resp.toJsonString()
        }

        let workingDir: ?Path = CliTool.resolveWorkingDirectory(cwd)

        let startTime = DateTime.now()

        try {
            // Windows 上 echo/dir/where/type 等 是 cmd.exe 内建命令，不能直接启动进程；
            // 仓颉 newProcess 不走 shell，必须用 "cmd.exe /C <command> <args>" 包裹执行。
            // 同理 PowerShell 内建命令也走 powershell.exe -Command。
            let (actualCommand, actualArgs) = wrapForWindowsShell(command, commandArgs)
            let subProcess = newProcess(
                actualCommand,
                actualArgs,
                env: envVars,
                redirectErr: true,
                workingDirectory: workingDir,
                // 修复（2026-11-28 psql 交互态阻塞）：stdin 用 Discard 而非 Pipe。
                // CliTool 从不向 stdin 写入，Pipe 模式会让 psql/python 等交互命令在参数解析失败时
                // 进入 REPL 等待 stdin，永久不退出；Discard 令子进程 stdin 立即 EOF，交互态即刻返回。
                stdInRedirect: ProcessRedirect.Discard
            )

            let result = if (captureOutput) {
                executeWithCapture(subProcess, timeout)
            } else {
                executeInherit(subProcess, timeout)
            }

            let endTime = DateTime.now()
            let durationMs = (endTime - startTime).toMilliseconds()

            return buildResult(
                result.exitCode == 0,
                result.exitCode,
                result.stdout,
                result.stderr,
                durationMs,
                command,
                argsStr,
                cwd: cwd,
                cwdApplied: cwd.isEmpty() || workingDir.isSome()
            )
        } catch (ex: Exception) {
            let endTime = DateTime.now()
            let durationMs = (endTime - startTime).toMilliseconds()

            LogUtils.error("[CliTool] Command execution failed: ${ex.message}")

            return buildResult(
                false,
                -1,
                "",
                "Command execution failed: ${ex.message}. Please ensure '${command}' is installed and available in PATH.",
                durationMs,
                command,
                argsStr,
                cwd: cwd,
                cwdApplied: false
            )
        }
    }

    // 判断命令是否为 `webmcp-cli tabs/pages open <同源应用地址>`。命中即拒绝，强制改走前端 navigate_url。
    protected static func isWebmcpCliAppUrlOpen(command: String, commandArgs: Array<String>): Bool {
        if (!command.contains("webmcp-cli")) {
            return false
        }
        if (commandArgs.size < 3) {
            return false
        }
        let sub = commandArgs[0]
        let action = commandArgs[1]
        if (!((sub == "tabs" || sub == "tab" || sub == "pages" || sub == "page") && action == "open")) {
            return false
        }
        let url = commandArgs[2]
        let markers = ["localhost:3031", "127.0.0.1:3031", "javatoarktsapi.uctoo.com", "/vue-pro/"]
        for (marker in markers) {
            if (url.contains(marker)) {
                return true
            }
        }
        return false
    }

    /// v12（2026-10-02 事故修复）：破坏性命令护栏。
    ///
    /// 事故经过：定时 crontab 触发的 agent 因为 question 解析为空，顺着历史上下文给自己"派活"，
    /// 执行了整目录递归删除，把 runtime 的 `target/` 编译产物和 `libs/` 第三方库全删了，
    /// 之后 runtime 编译不过，只能人工 `cjpm clean` + 全量重编（一次几十分钟）。
    ///
    /// 根因已修在 `AgentExecutionExecutor`（question 必须从 parameters 取 + 定时触发不续跑历史
    /// 上下文）。但根因修完不等于风险清零：CLI 侧此前**没有任何兜底**，agent 只要想删谁也拦不住。
    /// 这里是最后一道防线：破坏性命令命中受保护路径时直接拒绝，并把原因结构化回给 agent，
    /// 让它收到明确指令而不是"删完了才发现启动不了"。
    ///
    /// 命中条件（两者同时成立才拒绝）：
    ///   1. 命令属于破坏性集合（rm / del / rmdir / rd / Remove-Item / git clean / git reset / git checkout / ...）；
    ///   2. 目标路径命中受保护项——或是 runtime 自身目录树内的路径，
    ///      或是 `target|libs|src|sql|skills|logs|.codeartsdoer|.git|cjpm.toml|.env` 这类关键名字，
    ///      或是"没写路径"（默认作用于 cwd，而 cwd 就是 runtime 根目录）。
    ///
    /// 不拦截：客户项目自己目录里的删除（不在 runtime 目录树内、且不含上述关键名字），
    /// 因为那些本来就是 agent 正常工作的一部分。
    protected static func guardDestructive(command: String, commandArgs: Array<String>, cwd: String): ?String {
        let base = CliTool.basename(command).toAsciiLower()
        if (base.isEmpty()) {
            return None
        }

        let destructiveNames = ["rm", "del", "rmdir", "rd", "erase", "rmtree", "shred", "format", "diskutil"]
        var destructive = false
        for (n in destructiveNames) {
            if (base == n || base == "${n}.exe" || base == "${n}.cmd" || base == "${n}.com") {
                destructive = true
            }
        }
        // PowerShell 形态：`powershell -Command "Remove-Item -Recurse -Force xxx"`
        let joined = CliTool.joinTokens(command, commandArgs).toAsciiLower()
        if ((base.contains("powershell") || base.contains("pwsh")) && joined.contains("remove-item")) {
            destructive = true
        }
        // Git 抹工作区：`git clean -fd` / `git reset --hard` / `git checkout -- .`
        if (base == "git" || base == "git.exe") {
            if (commandArgs.size > 0) {
                let sub = commandArgs[0].toAsciiLower()
                if (sub == "clean" || sub == "reset" || sub == "checkout") {
                    destructive = true
                }
            }
        }
        if (!destructive) {
            return None
        }

        let root = CliTool.normalizePath(CliTool.runtimeRoot())
        let protectedNames = ["target", "libs", "sql", "skills", "logs", ".codeartsdoer",
            ".git", ".env", "cjpm.toml", "agents.md", "node_modules"]

        var targets = ArrayList<String>()
        for (a in commandArgs) {
            // 跳过 -rf / --force / /S /Q 这类开关，只保留像路径的实参
            if (!a.startsWith("-") && !a.startsWith("/") && !a.isEmpty()) {
                targets.add(a)
            }
        }
        if (targets.size == 0) {
            // 没写路径 = 作用于当前工作目录（默认就是 runtime 根目录），直接拒
            return Some("破坏性命令未指定路径，默认作用于当前工作目录（runtime 根目录）")
        }

        for (t in targets) {
            let norm = CliTool.normalizePath(t)
            if (norm.isEmpty()) {
                return Some("破坏性命令的路径为空，默认作用于 runtime 根目录")
            }
            for (name in protectedNames) {
                if (norm.contains(name)) {
                    return Some("目标路径命中受保护项 `${name}`（${t}）")
                }
            }
            if (!root.isEmpty()) {
                let abs = CliTool.normalizePath(CliTool.resolveUnder(cwd, t))
                if (!abs.isEmpty() && abs.contains(root)) {
                    return Some("目标路径位于 runtime 自身目录内（${t}）")
                }
            }
        }
        return None
    }

    /// 取命令的可执行名（去掉目录前缀与 .exe 之外不做其它处理）
    protected static func basename(command: String): String {
        let raw = command.trimAscii()
        if (raw.isEmpty()) {
            return ""
        }
        let norm = raw.replace("\\", "/")
        let idx = norm.lastIndexOf("/")
        if (let Some(i) <- idx && i + 1 < norm.size) {
            return norm[(i + 1)..].trimAscii()
        }
        norm.trimAscii()
    }

    /// 命令 + 实参拼成一行（仅用于关键字检测）
    protected static func joinTokens(command: String, commandArgs: Array<String>): String {
        var sb = StringBuilder()
        sb.append(command)
        for (a in commandArgs) {
            sb.append(" ")
            sb.append(a)
        }
        sb.toString()
    }

    /// 路径归一：反斜杠转斜杠 + 转小写，便于做包含判断
    protected static func normalizePath(p: String): String {
        if (p.isEmpty()) {
            return ""
        }
        p.trimAscii().replace("\\", "/").toAsciiLower()
    }

    /// runtime 自身根目录（进程工作目录）
    protected static func runtimeRoot(): String {
        try {
            getWorkingDirectory().toString()
        } catch (_: Exception) {
            ""
        }
    }

    /// 相对路径按 cwd 解析；相对路径串以 runtime 根目录为兜底
    protected static func resolveUnder(cwd: String, target: String): String {
        if (target.startsWith("/") || target.contains(":")) {
            return target
        }
        if (!cwd.isEmpty()) {
            return "${cwd}/${target}"
        }
        try {
            "${getWorkingDirectory().toString()}/${target}"
        } catch (_: Exception) {
            target
        }
    }

    /**
     * 把 cwd 参数解析成子进程工作目录。
     *
     * Round2 修复（本方法为新增）：cwd 之前只是被算出来却从未传给 newProcess，是死代码。
     *
     * 约束（依据 std.process.launch 文档）：workingDirectory 必须是**存在的目录**，
     * 不允许为空路径或包含空字符，否则 launch 抛 IllegalArgumentException。
     * 因此这里做 exists + isDirectory 双重校验，校验失败时降级为 None（继承当前进程工作目录），
     * 保证命令至少能跑起来，同时在日志里留下可追溯的线索。
     *
     * 返回：
     *   - None：未指定 cwd，或 cwd 非法（调用方会退化为进程当前工作目录）
     *   - Some(Path)：可直接传给 newProcess 的合法目录
     */
    protected static func resolveWorkingDirectory(cwd: String): ?Path {
        if (cwd.isEmpty()) {
            return None
        }
        try {
            if (exists(cwd) && FileInfo(cwd).isDirectory()) {
                LogUtils.info("[CliTool] Using working directory: ${cwd}")
                return Some(Path(cwd))
            }
            LogUtils.info("[CliTool] cwd is not an existing directory, fallback to process working directory: ${cwd}")
        } catch (ex: Exception) {
            LogUtils.info("[CliTool] Failed to resolve cwd '${cwd}': ${ex.message}, fallback to process working directory")
        }
        return None
    }

    /**
     * 带超时回收的命令执行（2026-11-28 cli_execute 阻塞修复）。
     *
     * 旧实现的两个致命点：
     *  1. stdoutFuture.get() / stderrFuture.get() 用无超时版本——子进程活着、管道未 EOF 时永久阻塞；
     *  2. wait 超时抛异常后不 terminate 子进程——psql/cmd.exe 与读管道线程泄漏。
     *
     * 新实现：
     *  - wait 用 try/catch 包住，超时（TimeoutException）即 terminate(force: true) 强杀进程；
     *  - Future.get 用带超时版本，超时 cancel 读线程；
     *  - 无论如何都在超时时返回 exitCode=-1 和明确的 timeout 标记，绝不让 agent 工具调用永久挂起。
     *
     * 注意：Duration 属 std.core（默认可见）；TimeoutException 属 std.core，用 catch(Exception) 统一兜。
     */
    protected static func executeWithCapture(subProcess: SubProcess, timeout: Int64): ExecutionResult {
        let timeoutDuration = Duration.second * timeout
        // 读管道的额外排空窗口：进程被杀后管道会 EOF，给 2s 让读线程正常收尾拿全量输出。
        let drainDuration = Duration.second * 2

        let stdoutFuture = spawn {
            => readStreamToEnd(subProcess.stdOutPipe)
        }

        let stderrFuture = spawn {
            => readStreamToEnd(subProcess.stdErrPipe)
        }

        var exitCode: Int64 = -1
        var timedOut = false
        try {
            exitCode = subProcess.wait(timeout: timeoutDuration)
        } catch (ex: Exception) {
            timedOut = true
            LogUtils.warn("[CliTool] wait timeout/failed (${ex.message}), terminating process forcefully")
            CliTool.terminateQuietly(subProcess)
        }

        // 带超时 get：进程已 terminate，管道应很快 EOF；仍卡住则 cancel 读线程并降级返回。
        var stdout = ""
        var stderr = ""
        try {
            stdout = stdoutFuture.get(drainDuration)
        } catch (ex: Exception) {
            stdoutFuture.cancel()
            LogUtils.warn("[CliTool] stdout drain timeout, reader cancelled")
        }
        try {
            stderr = stderrFuture.get(drainDuration)
        } catch (ex: Exception) {
            stderrFuture.cancel()
            LogUtils.warn("[CliTool] stderr drain timeout, reader cancelled")
        }

        if (timedOut) {
            let note = "[CliTool] command timed out after ${timeout}s, process terminated"
            let errText = if (stderr.isEmpty()) { note } else { "${stderr}\n${note}" }
            return ExecutionResult(-1, stdout, errText)
        }
        return ExecutionResult(exitCode, stdout, stderr)
    }

    /** terminate 的静默包装：进程可能已退出，terminate 会抛 ProcessException，这里吞掉即可。 */
    private static func terminateQuietly(subProcess: SubProcess): Unit {
        try {
            subProcess.terminate(force: true)
        } catch (ex: Exception) {
            LogUtils.info("[CliTool] terminate skipped: ${ex.message}")
        }
    }

    protected static func executeInherit(subProcess: SubProcess, timeout: Int64): ExecutionResult {
        let timeoutDuration = Duration.second * timeout
        var exitCode: Int64 = -1
        try {
            exitCode = subProcess.wait(timeout: timeoutDuration)
        } catch (ex: Exception) {
            LogUtils.warn("[CliTool] inherit wait timeout/failed (${ex.message}), terminating process")
            CliTool.terminateQuietly(subProcess)
            return ExecutionResult(-1, "", "[CliTool] command timed out after ${timeout}s, process terminated")
        }
        return ExecutionResult(exitCode, "", "")
    }

    protected static func readStreamToEnd(stream: InputStream): String {
        let buffer = Array<Byte>(4096, { _ => 0 })
        let result = StringBuilder()

        try {
            while (true) {
                let bytesRead = stream.read(buffer)
                if (bytesRead <= 0) {
                    break
                }
                // v8 实测修复：stdout 编码 fallback，避免 GBK 字符导致 UTF-8 解码失败返回空
                // 根因：Windows cmd.exe 输出含 GBK 字符（中文路径/环境变量），仓颉 String.fromUtf8 遇非法字节序列抛异常
                // 修复：UTF-8 失败则替换非法字符为 ? 后返回（非空），避免 agent 收到空 stdout 误判命令不可用
                // 备注：本项目仓颉环境无 String.fromGbk / charset4cj 库，不做 GBK 解码仅做容错替换
                let chunk = try {
                    String.fromUtf8(buffer[0..bytesRead])
                } catch (_: Exception) {
                    // UTF-8 解码失败，替换非法字符为 ? 后返回（避免空 stdout 让 agent 误判命令不可用）
                    // 仓颉 ArrayList 无 append/add/push API，改用 Array + 索引赋值（仓颉原生支持）
                    let safeBytes = Array<Byte>(bytesRead, { _ => 0 })
                    var safeIdx = 0
                    var i = 0
                    while (i < bytesRead) {
                        let b = buffer[i]
                        if (b < 0x80) {
                            // ASCII 字符（0-127）直接保留
                            safeBytes[safeIdx] = b
                            safeIdx++
                        } else {
                            // 非 ASCII 字符替换为 ?（0x3F）
                            safeBytes[safeIdx] = 0x3F
                            safeIdx++
                            if (i + 1 < bytesRead && (buffer[i + 1] & 0xC0) != 0x80) {
                                // 非连续 UTF-8 字节，跳过下一个字节避免截断
                            }
                        }
                        i++
                    }
                    String.fromUtf8(safeBytes[0..safeIdx])
                }
                result.append(chunk)
            }
        } catch (ex: Exception) {
            LogUtils.info("[CliTool] Error reading stream: ${ex.message}")
        }

        return result.toString()
    }

    /**
     * Windows 平台包裹命令到 cmd.exe /C 或 powershell.exe -Command 执行。
     *
     * 根因：仓颉 newProcess 直接启动进程，不走 shell，也不会自动在 PATH 中查找可执行文件。
     * v3 仅解决 cmd.exe/powershell 内建命令的包裹，但普通可执行文件（python/git/npm 等）
     * 未包裹导致 newProcess 找不到文件报 "The system cannot find the file specified."（v6 实测根因）。
     * v6 修复：所有命令统一走 cmd.exe /C，让 cmd.exe 负责 PATH 查找、内建命令执行、环境变量展开。
     * PowerShell 显式调用（powershell/pwsh）保持走 powershell.exe -Command。
     */
    protected static func wrapForWindowsShell(command: String, args: Array<String>): (String, Array<String>) {
        let lowerCmd = command.toAsciiLower()
        let isPs = lowerCmd == "powershell" || lowerCmd == "pwsh"

        // 拼接原始命令行字符串
        let cmdLine = StringBuilder()
        cmdLine.append(command)
        for (a in args) {
            cmdLine.append(" ")
            // 含空格的参数加引号包裹
            if (a.contains(" ") && !a.startsWith("\"")) {
                cmdLine.append("\"")
                cmdLine.append(a)
                cmdLine.append("\"")
            } else {
                cmdLine.append(a)
            }
        }
        let cmdLineStr = cmdLine.toString()

        // PowerShell 显式调用：走 powershell.exe -Command
        if (isPs) {
            let psArgs = ["-Command", cmdLineStr]
            // 仓颉 newProcess 不走 PATH，必须用绝对路径；System32 在所有 Windows 上存在
            let psExe = resolveWindowsExe("powershell.exe")
            LogUtils.info("[CliTool] Wrapped PowerShell command: ${psExe} -Command \"${cmdLineStr}\"")
            return (psExe, psArgs)
        }

        // v6 实测修复：所有其他命令统一走 cmd.exe /C，让 cmd.exe 负责 PATH 查找和内建命令执行
        // 根因：仓颉 newProcess 不走 shell，普通可执行文件（python/git/npm）不包裹会找不到文件
        // v8 实测修复：在命令前加 chcp 65001 >nul && ，让 cmd.exe 输出 UTF-8 编码
        // 根因：仓颉 readStreamToEnd 按 UTF-8 解码，Windows cmd.exe 默认输出 GBK（含中文路径/环境变量），解码失败导致 agent 收到空 stdout 误判命令不可用
        let cmdArgs = ["/C", "chcp 65001 >nul && " + cmdLineStr]
        let cmdExe = resolveWindowsExe("cmd.exe")
        LogUtils.info("[CliTool] Wrapped command via cmd.exe: ${cmdExe} /C \"chcp 65001 >nul && ${cmdLineStr}\"")
        return (cmdExe, cmdArgs)
    }

    /**
     * 解析 Windows 系统可执行文件的绝对路径。
     *
     * 根因：仓颉 newProcess 不走 shell，也不会自动在 PATH 中查找可执行文件。
     * cmd.exe / powershell.exe 是 Windows 必装组件，用 System32 绝对路径最稳妥；
     * 若 System32 路径不存在（极罕见），降级为裸文件名，交给系统解析。
     */
    protected static func resolveWindowsExe(exeName: String): String {
        // System32 在所有 Windows NT 衍生系统上存在
        let system32 = "C:\\Windows\\System32\\" + exeName
        // 简单存在性判断：仓颉 std.fs.Path 不便于判断文件存在，用 try-catch 包装
        try {
            let p = Path(system32)
            // 若能构造 Path 且不抛异常，认为存在；实际执行时若不存在会报错
            return system32
        } catch (_: Exception) {
            // 降级为裸文件名
            return exeName
        }
    }

    protected static func parseArgsArray(argsStr: String): Array<String> {
        if (argsStr.isEmpty()) {
            return []
        }

        try {
            let json = JsonValue.fromStr(argsStr)
            match (json) {
                case arr: JsonArray =>
                    let size = arr.size()
                    let result = ArrayList<String>()
                    for (i in 0..size) {
                        let item = arr[i]
                        match (item) {
                            case s: JsonString => result.add(s.getValue())
                            case _ => result.add(item.toString())
                        }
                    }
                    return result.toArray()
                case _ =>
                    LogUtils.info("[CliTool] Args is not a JSON array: ${argsStr}")
            }
        } catch (ex: Exception) {
            LogUtils.info("[CliTool] Failed to parse args as JSON array: ${argsStr}, treating as single arg")
        }

        return [argsStr]
    }

    protected static func parseEnvObject(envStr: String): Array<(String, String)> {
        if (envStr.isEmpty()) {
            return []
        }

        try {
            let json = JsonValue.fromStr(envStr)
            match (json) {
                case obj: JsonObject =>
                    let result = ArrayList<(String, String)>()
                    for ((key, value) in obj.getFields()) {
                        match (value) {
                            case s: JsonString => result.add((key, s.getValue()))
                            case _ => result.add((key, value.toString()))
                        }
                    }
                    return result.toArray()
                case _ =>
                    LogUtils.info("[CliTool] Env is not a JSON object: ${envStr}")
            }
        } catch (ex: Exception) {
            LogUtils.info("[CliTool] Failed to parse env as JSON object: ${envStr}")
        }

        return []
    }

    protected static func buildResult(
        success: Bool,
        exitCode: Int64,
        stdout: String,
        stderr: String,
        durationMs: Int64,
        command: String,
        args: String,
        cwd!: String = "",
        cwdApplied!: Bool = true
    ): String {
        let result = JsonObject()
        result.put("success", JsonBool(success))
        result.put("exit_code", JsonInt(exitCode))
        result.put("stdout", JsonString(truncateOutput(stdout)))
        result.put("stderr", JsonString(truncateOutput(stderr)))
        result.put("duration_ms", JsonInt(durationMs))
        result.put("command", JsonString(command))
        result.put("args", JsonString(args))
        // Round2：把工作目录回显给 agent，让它能自己判断 cwd 是否生效
        // （此前 cwd 是死代码，agent 只能靠试错发现"相对路径被解析到 runtime 根目录"）
        // 注意：std.env.getWorkingDirectory() 返回的是 Path 而不是 String，
        // 必须显式 toString()，否则 if 表达式两个分支类型（Path / String）不一致。
        let cwdDesc = if (cwd.isEmpty()) { getWorkingDirectory().toString() } else { cwd }
        result.put("cwd", JsonString(cwdDesc))
        result.put("cwd_applied", JsonBool(cwdApplied))

        return result.toJsonString()
    }

    protected static func truncateOutput(output: String, maxLength!: Int64 = 100000): String {
        if (output.size > maxLength) {
            return output[0..maxLength] + "\n... [output truncated, ${output.size - maxLength} more bytes]"
        }
        return output
    }

    protected static func extractString(args: HashMap<String, JsonValue>, key: String): String {
        if (let Some(value) <- args.get(key)) {
            match (value) {
                case jStr: JsonString =>
                    return jStr.getValue()
                case _ =>
                    let strValue = value.toString()
                    if (strValue.startsWith("\"") && strValue.endsWith("\"")) {
                        return strValue[1..(strValue.size - 1)]
                    }
                    return strValue
            }
        }
        return ""
    }

    protected static func extractBool(args: HashMap<String, JsonValue>, key: String, defaultValue: Bool): Bool {
        if (let Some(value) <- args.get(key)) {
            match (value) {
                case jStr: JsonString =>
                    let strVal = jStr.getValue().toAsciiLower()
                    return strVal == "true" || strVal == "1"
                case jBool: JsonBool =>
                    return jBool.getValue()
                case _ =>
                    return value.toString().toAsciiLower() == "true"
            }
        }
        return defaultValue
    }

    protected static func extractInt(args: HashMap<String, JsonValue>, key: String, defaultValue: Int64): Int64 {
        if (let Some(value) <- args.get(key)) {
            try {
                match (value) {
                    case jStr: JsonString =>
                        return Int64.parse(jStr.getValue())
                    case jInt: JsonInt =>
                        return jInt.getValue()
                    case _ =>
                        return Int64.parse(value.toString())
                }
            } catch (ex: Exception) {
                return defaultValue
            }
        }
        return defaultValue
    }
}

protected struct ExecutionResult {
    public let exitCode: Int64
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int64, stdout: String, stderr: String) {
        this.exitCode = exitCode
        this.stdout = stdout
        this.stderr = stderr
    }
}
