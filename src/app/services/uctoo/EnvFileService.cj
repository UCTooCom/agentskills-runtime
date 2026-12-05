/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import std.collection.*
import std.fs.{File, Path, remove, rename}
import std.regex.Regex
import std.sync.Mutex
import std.time.DateTime
import std.env.getWorkingDirectory
import magic.utils.getEnv
import magic.log.LogUtils

public enum EnvLineType {
    | Comment
    | Blank
    | KeyValue
}

public class EnvLine {
    public var lineType: EnvLineType = Blank
    public var key: Option<String> = None<String>
    public var value: Option<String> = None<String>
    public var rawLine: String = ""

    public init() {}

    public func isKeyValue(): Bool {
        match (lineType) {
            case KeyValue => true
            case _ => false
        }
    }
}

public class EnvFileService {
    private let envRegex = Regex("^\\s*([\\w.]+)\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^#]*)\\s*(?:#.*)?$")
    private let commentRegex = Regex("^\\s*#")

    /// 写互斥锁：`.env` 是「一个文件装 N 个键」，读-改-写天然非原子。
    /// 多个写入口（管理页/API/CLI/PC 启动）并发时若不加锁，会互相覆盖丢更新，
    /// 且固定 tmp 文件名会让并发写互相抢占临时文件（原子性失效）。
    /// 故所有写路径统一在本锁内完成「读 → 改 → 原子替换」整段。
    private static let envWriteMutex = Mutex()

    /// 进程内单调计数器：为每次原子写生成唯一 tmp 文件名（由 envWriteMutex 保护）。
    private static var tmpCounter: Int64 = 0

    public init() {}

    public func getEnvFilePath(): String {
        let envFilePath = getEnv("ENV_FILE_PATH")
        if (let Some(path) <- envFilePath) {
            if (!path.isEmpty()) {
                return path
            }
        }
        let workDir = getWorkingDirectory()
        "${workDir.toString()}/.env"
    }

    public func parseEnvFile(content: String): ArrayList<EnvLine> {
        let lines = ArrayList<EnvLine>()
        for (line in content.split("\n")) {
            let envLine = EnvLine()
            envLine.rawLine = line

            if (line.trimAscii().isEmpty()) {
                envLine.lineType = Blank
            } else if (let Some(_) <- commentRegex.find(line)) {
                envLine.lineType = Comment
            } else if (let Some(md) <- envRegex.find(line, group: true)) {
                envLine.lineType = KeyValue
                envLine.key = Some(md.matchString(1).trimAscii())
                var val = md.matchString(2).trimAscii()
                if (val.startsWith('"')) {
                    val = val.replace('"', "")
                } else if (val.startsWith("'")) {
                    val = val.replace("'", "")
                }
                envLine.value = Some(val)
            } else {
                envLine.lineType = Blank
            }
            lines.add(envLine)
        }
        lines
    }

    public func serializeEnvFile(lines: ArrayList<EnvLine>): String {
        let sb = StringBuilder()
        for (i in 0..lines.size) {
            let line = lines[i]
            match (line.lineType) {
                case KeyValue =>
                    let key = line.key.getOrThrow()
                    let value = line.value.getOrThrow()
                    sb.append("${key}=${value}")
                case _ =>
                    sb.append(line.rawLine)
            }
            if (i < lines.size - 1) {
                sb.append("\n")
            }
        }
        sb.toString()
    }

    public func readAllEnvValues(path: String): HashMap<String, String> {
        let result = HashMap<String, String>()
        try {
            let rawContent = File.readFrom(path)
            let content = String.fromUtf8(rawContent)
            LogUtils.info("EnvFileService", "Read .env file content, size: ${content.size}")
            let lines = parseEnvFile(content)
            for (line in lines) {
                if (line.isKeyValue()) {
                    if (let Some(k) <- line.key) {
                        if (let Some(v) <- line.value) {
                            result.add(k, v)
                        }
                    }
                }
            }
            LogUtils.info("EnvFileService", "Parsed ${result.size} key-value pairs from .env file")
        } catch (e: Exception) {
            LogUtils.error("EnvFileService", "Failed to read env file: ${e.message}")
        }
        result
    }

    public func readEnvValue(path: String, key: String): Option<String> {
        try {
            let content = String.fromUtf8(File.readFrom(path))
            let lines = parseEnvFile(content)
            for (line in lines) {
                if (line.isKeyValue()) {
                    if (let Some(k) <- line.key) {
                        if (k == key) {
                            return line.value
                        }
                    }
                }
            }
        } catch (e: Exception) {
            LogUtils.error("EnvFileService", "Failed to read env value for key ${key}: ${e.message}")
        }
        None<String>
    }

    public func writeEnvKeyValue(path: String, key: String, value: String): Bool {
        try {
            synchronized(EnvFileService.envWriteMutex) {
                this.writeEnvKeyValueLocked(path, key, value)
            }
        } catch (e: Exception) {
            LogUtils.error("EnvFileService", "Failed to write env key ${key}: ${e.message}")
            false
        }
    }

    public func writeEnvKeyValues(path: String, items: HashMap<String, String>): Bool {
        try {
            synchronized(EnvFileService.envWriteMutex) {
                this.writeEnvKeyValuesLocked(path, items)
            }
        } catch (e: Exception) {
            LogUtils.error("EnvFileService", "Failed to write env key values: ${e.message}")
            false
        }
    }

    /**
     * 真正删除 `.env` 中的键行（不是把值写成空串）。
     *
     * 供 ConfigWriteGateway.unset() 使用：此前 CLI `config unset` 走
     * `writeEnvKeyValue(key, "")`，键行仍在文件里、值被清空，语义上并未删除。
     *
     * 参数:
     *   - path: `.env` 文件路径
     *   - keys: 待删除的键名集合
     *
     * 返回:
     *   - Bool: 是否成功（文件不存在视为成功，无需删）
     */
    public func removeEnvKeys(path: String, keys: Array<String>): Bool {
        try {
            synchronized(EnvFileService.envWriteMutex) {
                this.removeEnvKeysLocked(path, keys)
            }
        } catch (e: Exception) {
            LogUtils.error("EnvFileService", "Failed to remove env keys: ${e.message}")
            false
        }
    }

    public func backupEnvFile(path: String): Option<String> {
        try {
            let timestamp = (DateTime.now() - DateTime.UnixEpoch).toMilliseconds()
            let backupPath = "${path}.backup-${timestamp}"
            let content = File.readFrom(path)
            File.writeTo(backupPath, content)
            LogUtils.info("EnvFileService", "Backed up env file to: ${backupPath}")
            Some(backupPath)
        } catch (e: Exception) {
            LogUtils.error("EnvFileService", "Failed to backup env file: ${e.message}")
            None<String>
        }
    }

    public func restoreBackup(backupPath: String, targetPath: String): Bool {
        try {
            let content = File.readFrom(backupPath)
            File.writeTo(targetPath, content)
            LogUtils.info("EnvFileService", "Restored env file from: ${backupPath}")
            true
        } catch (e: Exception) {
            LogUtils.error("EnvFileService", "Failed to restore backup: ${e.message}")
            false
        }
    }

    public func envFileExists(path: String): Bool {
        try {
            let content = File.readFrom(path)
            LogUtils.info("EnvFileService", ".env file exists at: ${path}")
            true
        } catch (e: Exception) {
            LogUtils.warn("EnvFileService", ".env file not found or unreadable at: ${path}, error: ${e.message}")
            false
        }
    }

    private func readEnvFileContent(path: String): String {
        String.fromUtf8(File.readFrom(path))
    }

    /**
     * 单键写入（调用方须已持有 envWriteMutex）。
     */
    private func writeEnvKeyValueLocked(path: String, key: String, value: String): Bool {
        let content = readEnvFileContent(path)
        let lines = parseEnvFile(content)
        var found = false
        for (i in 0..lines.size) {
            if (lines[i].isKeyValue()) {
                if (let Some(k) <- lines[i].key) {
                    if (k == key) {
                        lines[i].value = Some(value)
                        found = true
                        break
                    }
                }
            }
        }
        if (!found) {
            let newLine = EnvLine()
            newLine.lineType = KeyValue
            newLine.key = Some(key)
            newLine.value = Some(value)
            newLine.rawLine = "${key}=${value}"
            lines.add(newLine)
        }
        let newContent = serializeEnvFile(lines)
        this.atomicWriteFileLocked(path, newContent)
        true
    }

    /**
     * 多键写入（调用方须已持有 envWriteMutex）。
     */
    private func writeEnvKeyValuesLocked(path: String, items: HashMap<String, String>): Bool {
        let content = readEnvFileContent(path)
        let lines = parseEnvFile(content)
        for ((key, value) in items) {
            var found = false
            for (i in 0..lines.size) {
                if (lines[i].isKeyValue()) {
                    if (let Some(k) <- lines[i].key) {
                        if (k == key) {
                            lines[i].value = Some(value)
                            found = true
                            break
                        }
                    }
                }
            }
            if (!found) {
                let newLine = EnvLine()
                newLine.lineType = KeyValue
                newLine.key = Some(key)
                newLine.value = Some(value)
                newLine.rawLine = "${key}=${value}"
                lines.add(newLine)
            }
        }
        let newContent = serializeEnvFile(lines)
        this.atomicWriteFileLocked(path, newContent)
        true
    }

    /**
     * 删除指定键行（调用方须已持有 envWriteMutex）。
     *
     * 保留注释行与空行，仅移除匹配键的 KeyValue 行。
     */
    private func removeEnvKeysLocked(path: String, keys: Array<String>): Bool {
        if (keys.isEmpty()) {
            return true
        }
        let content = readEnvFileContent(path)
        let lines = parseEnvFile(content)
        let kept = ArrayList<EnvLine>()
        for (line in lines) {
            var drop = false
            if (line.isKeyValue()) {
                if (let Some(k) <- line.key) {
                    for (target in keys) {
                        if (k == target) {
                            drop = true
                            break
                        }
                    }
                }
            }
            if (!drop) {
                kept.add(line)
            }
        }
        let newContent = serializeEnvFile(kept)
        this.atomicWriteFileLocked(path, newContent)
        true
    }

    /**
     * 原子替换文件内容（调用方须已持有 envWriteMutex）。
     *
     * tmp 文件名唯一化：原实现固定用 `${path}.tmp`，并发写时多个线程会写同一个
     * 临时文件、互相覆盖，导致「原子替换」退化成「最后一次写覆盖前面的内容」。
     * 现改为 `${path}.tmp-${毫秒时间戳}-${进程内单调计数器}`，
     * 计数器由 envWriteMutex 保护（读-改-写整段在锁内，不会重号）。
     *
     * 注意：`std.sync.Mutex` 不可重入（同线程二次 lock 会阻塞），
     * 故本方法不自行加锁，只允许已持锁的 `*Locked` 路径调用。
     */
    private func atomicWriteFileLocked(path: String, content: String): Unit {
        let timestamp = (DateTime.now() - DateTime.UnixEpoch).toMilliseconds()
        EnvFileService.tmpCounter++
        let tmpPath = "${path}.tmp-${timestamp}-${EnvFileService.tmpCounter}"
        File.writeTo(tmpPath, content.toArray())
        try {
            rename(Path(tmpPath), to: Path(path), overwrite: true)
        } catch (e: Exception) {
            File.writeTo(path, content.toArray())
            try {
                remove(Path(tmpPath))
            } catch (_: Exception) {}
        }
    }
}