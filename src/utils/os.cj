/*
 * Copyright (c) Huawei Technologies Co., Ltd. 2024-2025. All rights reserved.
 */
package magic.utils

@When[cjc_version < "1.0.0"]
import std.core.Duration
@When[cjc_version < "1.0.0"]
import std.sync.sleep

@When[cjc_version < "1.0.0"]
import std.os.process.{Process, ProcessRedirect, SubProcess}
//--------------------------------------------------------
@When[cjc_version >= "1.0.0"]
import std.process.{launch, ProcessRedirect, SubProcess}

import std.env.{getVariable, setVariable, getVariables, getWorkingDirectory}
//======================================================

@When[cjc_version < "1.0.0"]
import std.os.getEnv as stdGetEnv
@When[cjc_version < "1.0.0"]
import std.os.setEnv as stdSetEnv

import std.collection.HashMap
import std.fs.Path

@When[cjc_version < "1.0.0"]
protected func getEnv(envVarName: String): Option<String> {
    stdGetEnv(envVarName)
}
@When[cjc_version >= "1.0.0"]
protected func getEnv(envVarName: String): Option<String> {
    getVariable(envVarName)
}

@When[cjc_version < "1.0.0"]
protected func setEnv(envVarName: String, value: String): Unit {
    stdSetEnv(envVarName, value)
}
@When[cjc_version >= "1.0.0"]
protected func setEnv(envVarName: String, value: String): Unit {
    setVariable(envVarName, value)
}

/**
 * 解析 runtime 根目录，替代历史上写死的开发机绝对路径。
 *
 * 解析优先级：
 *   1. 环境变量 AGENTSKILLS_RUNTIME_HOME（显式部署配置，可指向任意安装位置）
 *   2. 进程工作目录 getWorkingDirectory()（cjpm run / 从项目根启动时的默认值）
 *
 * 约定与 CrudGenService.getCodeGenBasePath 的 CODE_GEN_BASE_PATH 一致：
 * 都是「环境变量优先，缺省用工作目录」，因此不再需要在源码里固化任何机器路径。
 *
 * 返回空串表示两者都不可用，由调用方自行降级。
 */
public func resolveRuntimeRoot(): String {
    if (let Some(p) <- getEnv("AGENTSKILLS_RUNTIME_HOME")) {
        let trimmed = p.trimAscii()
        if (!trimmed.isEmpty()) {
            return trimmed
        }
    }
    try {
        getWorkingDirectory().toString()
    } catch (_: Exception) {
        ""
    }
}

/**
 * 创建并启动子进程。
 *
 * Round2 修复：新增 workingDirectory 形参。
 * 根因：调用方（CliTool）早就解析出了 cwd，但旧签名没有这个形参，
 * 导致 `cli_execute` 的 cwd 参数是死代码 —— 子进程永远在 runtime 根目录执行，
 * 任何相对路径脚本都会 "can't open file ..."。
 *
 * 依据 std.process.launch 签名（cjc 1.0.0+）：
 *   launch(command, arguments, workingDirectory!: ?Path = None, environment!: ?Map<String,String> = None, ...)
 * workingDirectory 必须是**存在的目录**，且不允许为空路径或包含空字符，
 * 因此调用方在传入前必须先做存在性校验（见 CliTool.resolveWorkingDirectory）。
 */
@When[cjc_version >= "1.0.0"]
protected func newProcess(name: String, args: Array<String>, env!: Array<(String, String)> = [],
                          redirectErr!: Bool = true, workingDirectory!: ?Path = None,
                          stdInRedirect!: ProcessRedirect = ProcessRedirect.Pipe): SubProcess {
    let allEnv = HashMap(getVariables())
    allEnv.add(all: env)
    // 修复（2026-11-28 cli_execute 阻塞）：默认 Pipe 保持既有行为，新增命名参数允许调用方传 Discard。
    // psql/python 等交互命令在参数解析失败时会进入 REPL 等 stdin，Pipe 且无人写入/关闭 ⇒ 子进程永不退出，
    // 连带 stdout/stderr 读管道线程永久阻塞。CliTool 传 Discard 后子进程 stdin 立即 EOF，交互态即刻退出。
    if (redirectErr) {
        return launch(
            name, args,
            workingDirectory: workingDirectory,
            environment: allEnv,
            stdIn: stdInRedirect,
            stdOut: ProcessRedirect.Pipe,
            stdErr: ProcessRedirect.Pipe
        )
    } else {
        return launch(
            name, args,
            workingDirectory: workingDirectory,
            environment: allEnv,
            stdIn: stdInRedirect,
            stdOut: ProcessRedirect.Pipe
        )
    }
}

/**
 * cjc < 1.0.0 分支：std.os.process.launch 不保证支持 workingDirectory 命名参数，
 * 这里保持旧行为（忽略该参数，子进程继承当前进程工作目录），仅保证签名兼容。
 * 当前项目 cjpm.toml 声明 cjc-version = "1.1.3"，实际走的是上面的分支。
 */
@When[cjc_version < "1.0.0"]
protected func newProcess(name: String, args: Array<String>, env!: Array<(String, String)> = [],
                          redirectErr!: Bool = true, workingDirectory!: ?Path = None,
                          stdInRedirect!: ProcessRedirect = ProcessRedirect.Pipe): SubProcess {
    let allEnv = HashMap(getVariables())
    allEnv.add(all: env)
    // 与 >= 1.0.0 分支同签名：stdInRedirect 默认 Pipe，CliTool 传 Discard 防交互命令永久等 stdin
    if (redirectErr) {
        return launch(
            name, args,
            environment: allEnv,
            stdIn: stdInRedirect,
            stdOut: ProcessRedirect.Pipe,
            stdErr: ProcessRedirect.Pipe
        )
    } else {
        return launch(
            name, args,
            environment: allEnv,
            stdIn: stdInRedirect,
            stdOut: ProcessRedirect.Pipe
        )
    }
}

protected func sleep2(ms: Int64): Unit {
    sleep(Duration.millisecond * ms)
}

@When[os == "Windows"]
foreign {
    func GetCommandLineW(): CPointer<UInt16>

    func CommandLineToArgvW(
        lpCmdLine: CPointer<UInt16>,
        pNumArgs: CPointer<IntNative>
    ): CPointer<CPointer<UInt16>>

    func LocalFree(ptr: CPointer<CPointer<UInt16>>): Unit

    func WideCharToMultiByte(
        CodePage: UIntNative,
        dwFlags: UInt32,
        lpWideCharStr: CPointer<UInt16>,
        cchWideChar: IntNative,
        lpMultiByteStr: CPointer<Byte>,
        cbMultiByte: IntNative,
        lpDefaultChar: CPointer<Unit>,
        lpUsedDefaultChar: CPointer<Unit>
    ): IntNative
}

@When[os == "Windows"]
unsafe func convertToUtf8(wideStr: CPointer<UInt16>): String {
    let NULL = CPointer<Unit>()
    let CP_UTF8: UIntNative = 65001
    // Compute the length of UTF8 bytes (including null terminator)
    let lenWithNull = WideCharToMultiByte(CP_UTF8, 0, wideStr, -1, CPointer<Byte>(), 0, NULL, NULL)
    // The actual string length without null terminator
    let len = lenWithNull - 1

    if (len <= 0) {
        return ""
    }

    // Allocate memory
    let utf8bytes = LibC.malloc<Byte>(count: Int64(lenWithNull))
    try {
        // Convert to UTF8 bytes
        WideCharToMultiByte(CP_UTF8, 0, wideStr, -1, utf8bytes, lenWithNull, NULL, NULL)
        // Convert to String, excluding the null terminator
        return String.fromUtf8(
            Array<Byte>(Int64(len), { i => utf8bytes.read(i) })
        )
    } finally {
        LibC.free(utf8bytes)
    }
}

@When[os == "Windows"]
public func winGetArgs(): Array<String> {
    var numArgs: IntNative = 0
    let argv: CPointer<CPointer<UInt16>>
    // Get arguments via Windows APIs
    unsafe {
        let cmdLine = GetCommandLineW()
        argv = CommandLineToArgvW(cmdLine, inout numArgs)
    }
    // Convert arguments to UTF8 strings
    // The first argument is the commandline, skip it
    return Array<String>(Int64(numArgs) - 1, { i =>
        let index = i + 1
        let wCharPtr = unsafe { argv.read(Int64(index)) }
        unsafe { convertToUtf8(wCharPtr) }
    })
}