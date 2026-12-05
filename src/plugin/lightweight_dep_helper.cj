/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.plugin

import std.collection.{ArrayList, HashMap}
import std.fs.{Path, File, exists}
import std.env.{getVariable, setVariable, getWorkingDirectory}
import std.core.StringBuilder
import magic.log.LogUtils

/**
 * LightweightDepHelper —— 插件轻量化方案宿主侧核心助手
 *
 * 职责（design.md §3.1）：
 *   1. 宿主 bin 路径推导（跨平台，首次调用后缓存）
 *   2. 跨平台 DLL 文件名归一化（resolveDepDllName）
 *   3. 子进程 PATH 构建（宿主 bin 前置）
 *   4. L2 动态库轨 DLL 搜索路径设置
 *   5. 独有依赖就绪检查 + 自动复制
 *   6. 引用计数文件读写（plugin-unique-deps.json）
 *   7. 宿主自身 DLL 保护判断（pc-install-manifest.json）
 *
 * 仓颉字符字面量规则（关键！）：
 *   - s[i] 返回 Byte (UInt8)，不是 char
 *   - 字符字面值写 b'x'（Byte literal），不是 'x'
 *   - 字符串比较用 .indexOf("str") / .contains("str")
 *   - trim 方法是 .trimAscii()，不是 .trim()
 */
public class LightweightDepHelper {
    private var _hostBinPath: ?String = None
    private var _platform: ?Platform = None

    public init() {}

    // ── 平台检测 ──────────────────────────────────────────────────

    public func getPlatform(): Platform {
        match (this._platform) { case Some(p) => return p case None => () }
        let os = match (getVariable("OS")) { case Some(v) => v case None => "" }
        let p: Platform
        if (os.contains("Windows")) { p = Platform.Windows }
        else {
            let uname = match (getVariable("UNAME")) { case Some(v) => v case None => "" }
            if (uname.contains("Darwin")) { p = Platform.MacOS } else { p = Platform.Linux }
        }
        this._platform = Some(p)
        return p
    }

    // ── 宿主 bin 路径推导 ──────────────────────────────────────────

    public func getHostBinPath(): String {
        match (this._hostBinPath) { case Some(p) => return p case None => () }
        let candidates = ArrayList<String>()
        let cwd = getWorkingDirectory().toString()
        candidates.add("${cwd}/target/release/bin")
        candidates.add("${cwd}/target/debug/bin")
        candidates.add("bin")
        for (candidate in candidates) {
            let path = Path(candidate)
            if (exists(path)) { this._hostBinPath = Some(candidate); return candidate }
        }
        let fallback = candidates[0]
        this._hostBinPath = Some(fallback)
        LogUtils.warn("[LightweightDepHelper] 宿主 bin 路径推导失败，兜底: ${fallback}")
        return fallback
    }

    public func getHostBinPathOrPanic(): String {
        let p = this.getHostBinPath()
        if (!exists(Path(p))) { throw Exception("宿主 bin 目录不存在: ${p}") }
        return p
    }

    // ── DLL 文件名归一化 ──────────────────────────────────────────

    public func resolveDepDllName(depName: String): String {
        let suffix: String
        match (this.getPlatform()) {
            case Platform.Windows => suffix = "dll"
            case Platform.Linux => suffix = "so"
            case Platform.MacOS => suffix = "dylib"
        }
        return "lib${depName}.${suffix}"
    }

    // ── 子进程 PATH 构建 ──────────────────────────────────────────

    public func buildChildProcessPath(origPath: String): String {
        let hostBin = this.getHostBinPathOrPanic()
        let sep: String = match (this.getPlatform()) { case Platform.Windows => ";" case _ => ":" }
        if (origPath.isEmpty()) { return hostBin }
        return "${hostBin}${sep}${origPath}"
    }

    // ── L2 动态库轨 DLL 搜索路径设置 ──────────────────────────────

    public func setDllSearchDir(hostBinPath: String): Bool {
        match (this.getPlatform()) {
            case Platform.Windows =>
                let orig = match (getVariable("PATH")) { case Some(v) => v case None => "" }
                let newVal: String = if (orig.isEmpty()) { hostBinPath } else { "${hostBinPath};${orig}" }
                setVariable("PATH", newVal)
                LogUtils.info("[LightweightDepHelper] Windows PATH 前置宿主 bin: ${hostBinPath}")
                return true
            case Platform.Linux =>
                let orig = match (getVariable("LD_LIBRARY_PATH")) { case Some(v) => v case None => "" }
                let newVal: String = if (orig.isEmpty()) { hostBinPath } else { "${hostBinPath}:${orig}" }
                setVariable("LD_LIBRARY_PATH", newVal)
                LogUtils.info("[LightweightDepHelper] Linux LD_LIBRARY_PATH 前置宿主 bin: ${hostBinPath}")
                return true
            case Platform.MacOS =>
                let orig = match (getVariable("DYLD_LIBRARY_PATH")) { case Some(v) => v case None => "" }
                let newVal: String = if (orig.isEmpty()) { hostBinPath } else { "${hostBinPath}:${orig}" }
                setVariable("DYLD_LIBRARY_PATH", newVal)
                LogUtils.info("[LightweightDepHelper] macOS DYLD_LIBRARY_PATH 前置宿主 bin: ${hostBinPath}")
                return true
        }
    }

    // ── 独有依赖处理 ──────────────────────────────────────────────

    public func ensureUniqueDepsReady(deps: ArrayList<String>, pluginName: String): Unit {
        let hostBin = this.getHostBinPathOrPanic()
        let refFile = this.loadRefCount()

        for (depName in deps) {
            let dllName = this.resolveDepDllName(depName)
            let targetPath = Path("${hostBin}/${dllName}")

            if (exists(targetPath)) {
                this.incRefCount(depName, pluginName, refFile)
                let cnt = this.getDepRefCount(depName, refFile)
                LogUtils.info("[LightweightDepHelper] 独有依赖已就位: ${dllName} (count=${cnt})")
                continue
            }

            let sourcePath = this.findDepSourcePath(depName, dllName)
            match (sourcePath) {
                case Some(src) =>
                    try {
                        let srcBytes = File.readFrom(src)
                        File.writeTo(targetPath.toString(), srcBytes)
                        LogUtils.info("[LightweightDepHelper] 独有依赖已复制: ${src} -> ${hostBin}/${dllName}")
                        this.incRefCount(depName, pluginName, refFile)
                    } catch (e: Exception) {
                        throw Exception("独有依赖复制失败: ${depName} (from=${src}, error=${e.message})")
                    }
                case None =>
                    throw Exception("独有依赖 DLL 不存在: ${depName} (期望位置: ${hostBin}/${dllName} 或开发环境 libs/)")
            }
        }
        this.saveRefCount(refFile)
    }

    private func findDepSourcePath(depName: String, dllName: String): ?String {
        let candidates = ArrayList<String>()
        let cwd = getWorkingDirectory().toString()
        candidates.add("${cwd}/libs/${depName}/target/release/bin/${dllName}")
        candidates.add("${cwd}/libs/${depName}/target/release/${dllName}")
        candidates.add("${cwd}/target/release/bin/${dllName}")
        for (cand in candidates) { if (exists(Path(cand))) { return Some(cand) } }
        return None
    }

    // ── 引用计数 ──────────────────────────────────────────────────

    public func loadRefCount(): RefCountFile {
        let path = this.refCountFilePath()
        if (!exists(Path(path))) { return RefCountFile() }
        try {
            let text = String.fromUtf8(File.readFrom(path))
            return RefCountFile.fromJsonText(text)
        } catch (_: Exception) {
            LogUtils.warn("[LightweightDepHelper] plugin-unique-deps.json 损坏，重建")
            return RefCountFile()
        }
    }

    public func saveRefCount(file: RefCountFile): Unit {
        let path = this.refCountFilePath()
        try {
            let content = file.toJsonString()
            File.writeTo(path, content.toArray())
        } catch (e: Exception) {
            LogUtils.error("[LightweightDepHelper] 引用计数保存失败: ${e.message}")
        }
    }

    public func incRefCount(depName: String, pluginName: String, file: RefCountFile): Unit {
        let list: ArrayList<String>
        if (let Some(existing) <- file.depRefs.get(depName)) {
            list = existing
        } else {
            list = ArrayList<String>()
            file.depRefs.add(depName, list)
        }
        if (!list.contains(pluginName)) { list.add(pluginName) }
    }

    public func decRefCount(depName: String, pluginName: String, file: RefCountFile): Int {
        match (file.depRefs.get(depName)) {
            case Some(list) =>
                let newList = ArrayList<String>()
                for (p in list) { if (p != pluginName) { newList.add(p) } }
                if (newList.size == 0) { file.depRefs.remove(depName) }
                else { file.depRefs.add(depName, newList) }
                newList.size
            case None => 0
        }
    }

    public func getDepRefCount(depName: String, file: RefCountFile): Int {
        match (file.depRefs.get(depName)) { case Some(list) => list.size case None => 0 }
    }

    // ── 宿主自身 DLL 保护 ────────────────────────────────────────

    public func isDepInHostManifest(depName: String): Bool {
        let dllName = this.resolveDepDllName(depName)
        let manifestPath = this.manifestFilePath()
        if (!exists(Path(manifestPath))) { return false }
        try {
            let text = String.fromUtf8(File.readFrom(manifestPath))
            return text.contains("\"${dllName}\"") || text.contains("\"${depName}\"")
        } catch (_: Exception) { return false }
    }

    // ── 文件路径 ──────────────────────────────────────────────────

    private func refCountFilePath(): String {
        let hostBin = this.getHostBinPath()
        let binPath = Path(hostBin).normalize()
        return "${binPath}/../plugin-unique-deps.json"
    }

    private func manifestFilePath(): String {
        let hostBin = this.getHostBinPath()
        let binPath = Path(hostBin).normalize()
        return "${binPath}/../pc-install-manifest.json"
    }
}

/// 平台枚举
public enum Platform { | Windows | Linux | MacOS }

/**
 * plugin-unique-deps.json 引用计数文件模型
 *
 * JSON schema 固定：{"schemaVersion":1,"depRefs":{"my_sdk":["plugin_a","plugin_b"]}}
 *
 * 仓颉 String API 要点：
 *   s[i] → Byte (UInt8)；字符比较用 b'x' 字面值
 *   s.trimAscii() → String；trim() 不存在
 *   s.indexOf(substr) → Option<Int64>；indexOf 不支持 fromOffset
 *   s[a..b] → String 切片（Byte 索引）
 *   s[a..].toString() → 从 a 到末尾
 */
public class RefCountFile {
    public var depRefs: HashMap<String, ArrayList<String>>
    public var schemaVersion: Int64 = 1

    public init() { this.depRefs = HashMap<String, ArrayList<String>>() }

    /**
     * 极简 JSON 解析，只处理我们自己写的固定 schema。
     * 全部用字符串 indexOf 操作（避免 Byte 字符比较陷阱）。
     */
    public static func fromJsonText(text: String): RefCountFile {
        let r = RefCountFile()

        // ── 1. schemaVersion ──
        // 找 "schemaVersion" 然后找冒号后的数字串
        let verKey = "\"schemaVersion\""
        let verIdxOpt = text.indexOf(verKey)
        if (!verIdxOpt.isNone()) {
            let verIdx = verIdxOpt.getOrThrow()
            let afterKey = text[verIdx + verKey.size..text.size].toString()
            let colonOpt = afterKey.indexOf(":")
            if (!colonOpt.isNone()) {
                // 从冒号后截取剩余文本
                let rest = afterKey[colonOpt.getOrThrow() + 1..afterKey.size].toString()
                // trimAscii 然后找第一个非数字位置
                let trimmed = rest.trimAscii()
                // 用字符串比较找数字边界（避免 Byte 字符比较陷阱）
                // "0123456789" 是 ASCII 数字集合
                let digits = "0123456789"
                var numEnd: Int64 = 0
                while (numEnd < trimmed.size) {
                    let ch = trimmed[numEnd]
                    // Byte → String：构造单字节字符串后检查是否是数字
                    let chStr = trimmed[numEnd..numEnd + 1].toString()
                    if (digits.contains(chStr)) { numEnd += 1 } else { break }
                }
                if (numEnd > 0) {
                    let numStr = trimmed[0..numEnd].toString()
                    let numOpt = parseInt64(numStr)
                    if (!numOpt.isNone()) { r.schemaVersion = numOpt.getOrThrow() }
                }
            }
        }

        // ── 2. depRefs 块 ──
        let refsKey = "\"depRefs\""
        let refsIdxOpt = text.indexOf(refsKey)
        if (refsIdxOpt.isNone()) { return r }
        let refsIdx = refsIdxOpt.getOrThrow()

        // 从 depRefs key 之后找 {
        let afterRefs = text[refsIdx + refsKey.size..text.size].toString()
        let braceOpt = afterRefs.indexOf("{")
        if (braceOpt.isNone()) { return r }

        // 从 { 之后开始找匹配的 }
        let afterBrace = afterRefs[braceOpt.getOrThrow() + 1..afterRefs.size].toString()
        let refsBlock = extractUntilMatchingBrace(afterBrace)

        // ── 3. 遍历 refsBlock 找每个 "depName" : ["p1","p2"] 项 ──
        // 顶层按逗号拆分（不含嵌套对象）
        let items = splitTopLevelCommas(refsBlock)
        for (item in items) {
            let trimmed = item.trimAscii()
            if (trimmed.isEmpty()) { continue }

            // 找 depName（第一个 "..."）
            let q1Opt = trimmed.indexOf("\"")
            if (q1Opt.isNone()) { continue }
            let q1 = q1Opt.getOrThrow()
            let afterQ1 = trimmed[q1 + 1..trimmed.size].toString()
            let q2Opt = afterQ1.indexOf("\"")
            if (q2Opt.isNone()) { continue }
            let q2 = q2Opt.getOrThrow()
            let depName = afterQ1[0..q2].toString()

            // 从 depName 结束后找 [ ... ]
            let afterDepName = afterQ1[q2 + 1..afterQ1.size].toString()
            let bracketOpt = afterDepName.indexOf("[")
            if (bracketOpt.isNone()) { continue }
            let afterBracket = afterDepName[bracketOpt.getOrThrow() + 1..afterDepName.size].toString()
            let arrEndOpt = afterBracket.indexOf("]")
            if (arrEndOpt.isNone()) { continue }
            let arrInner = afterBracket[0..arrEndOpt.getOrThrow()].toString()
            let plugins = parseStringArray(arrInner)
            r.depRefs.add(depName, plugins)
        }

        return r
    }

    /// 从字符串开头提取数字结束位置（用字符串 contains 检查）
    private static func findNumEnd(s: String): Int64 {
        let digits = "0123456789"
        var i: Int64 = 0
        while (i < s.size) {
            let chStr = s[i..i + 1].toString()
            if (digits.contains(chStr)) { i += 1 } else { break }
        }
        i
    }

    /// 极简 Int64 解析（处理负数）—— 全部用字符串操作
    private static func parseInt64(s: String): ?Int64 {
        if (s.isEmpty()) { return None }
        var neg = false
        var digits: String = s
        if (s[0..1].toString() == "-") {
            neg = true
            digits = s[1..s.size].toString()
        }
        if (digits.isEmpty()) { return None }
        let digitChars = "0123456789"
        var result: Int64 = 0
        var i: Int64 = 0
        while (i < digits.size) {
            let chStr = digits[i..i + 1].toString()
            if (!digitChars.contains(chStr)) { return None }
            // 用字符串 indexOf 算出数字值
            let val = digitChars.indexOf(chStr)
            if (val.isNone()) { return None }
            result = result * 10 + val.getOrThrow()
            i += 1
        }
        return Some(if (neg) { -result } else { result })
    }

    /// 从 afterBrace 提取到匹配 } 之前的内容（处理嵌套，用字符串比较）
    private static func extractUntilMatchingBrace(s: String): String {
        var depth: Int64 = 1  // 调用方已跳过第一个 {
        var i: Int64 = 0
        while (i < s.size) {
            let chStr = s[i..i + 1].toString()
            if (chStr == "{") { depth += 1 }
            else if (chStr == "}") {
                depth -= 1
                if (depth == 0) { return s[0..i].toString() }
            }
            i += 1
        }
        return s
    }

    /// 按顶层 , 分割（不处理嵌套引号）
    private static func splitTopLevelCommas(s: String): ArrayList<String> {
        let result = ArrayList<String>()
        var cur = StringBuilder()
        var i: Int64 = 0
        while (i < s.size) {
            let chStr = s[i..i + 1].toString()
            if (chStr == ",") {
                result.add(cur.toString())
                cur = StringBuilder()
            } else {
                cur.append(chStr)
            }
            i += 1
        }
        let last = cur.toString()
        if (!last.trimAscii().isEmpty()) { result.add(last) }
        result
    }

    /// 解析 ["a","b","c"] 去掉首尾括号后的内部文本
    private static func parseStringArray(arrText: String): ArrayList<String> {
        let result = ArrayList<String>()
        let trimmed = arrText.trimAscii()
        if (trimmed.isEmpty()) { return result }
        // 找所有 "..." 段
        var searchFrom: Int64 = 0
        while (true) {
            let rest = trimmed[searchFrom..trimmed.size].toString()
            let q1Opt = rest.indexOf("\"")
            if (q1Opt.isNone()) { break }
            let q1 = q1Opt.getOrThrow()
            let rest2 = rest[q1 + 1..rest.size].toString()
            let q2Opt = rest2.indexOf("\"")
            if (q2Opt.isNone()) { break }
            let q2 = q2Opt.getOrThrow()
            let val = rest2[0..q2].toString()
            result.add(val)
            searchFrom += q1 + 1 + q2 + 1
        }
        return result
    }

    /// 极简 JSON 拼接（与 fromJsonText 对称）
    public func toJsonString(): String {
        let sb = StringBuilder()
        sb.append("{\"schemaVersion\":")
        sb.append(this.schemaVersion.toString())
        sb.append(",\"depRefs\":{")
        let keys = this.depRefs.keys()
        var first = true
        for (depName in keys) {
            if (!first) { sb.append(",") }
            first = false
            sb.append("\"")
            sb.append(depName)
            sb.append("\":[")
            let plugins = this.depRefs[depName]
            var firstp = true
            for (p in plugins) {
                if (!firstp) { sb.append(",") }
                firstp = false
                sb.append("\"")
                sb.append(p)
                sb.append("\"")
            }
            sb.append("]")
        }
        sb.append("}}")
        sb.toString()
    }
}
