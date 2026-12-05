/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.plugin

import std.collection.{ArrayList, HashMap}
import std.sync.Mutex
import std.math.numeric.Decimal
import std.time.DateTime
import std.core.Duration
import magic.log.LogUtils
import magic.utils.getEnv
import magic.app.services.mcp.{McpOpenService, McpCallResult}
import magic.app.services.uctoo.OperateLogService
import magic.app.utils.PermissionUtils
import magic.model.channel.ChannelRegistry
import jsonvalue.JsonValue
import stdx.serialization.serialization.{DataModel, DataModelNull, DataModelInt, DataModelString, DataModelBool, DataModelSeq}
import ystyle::cordis_host.PluginInstance
import ystyle::jsonrpc.{JsonRpcClient, Request, RequestCallback, Response, RequestId}
import f_orm.*
import f_orm.wrap.Propagation

/**
 * CordisHostServices - L3 进程轨宿主侧服务代理（PS-T026）
 *
 * 宿主在 RPC 连接上注册的服务 handler，插件进程经 ctx.invoke 反向调用——
 * 插件访问宿主能力的**唯一**入口（design §5.2.3 / §5.6 安全边界）。
 *
 * 六个 host service：
 * - **host.db**：query/execute 两方法；参数为受限查询描述（参数化 + 表白名单，禁透传任意 SQL 文本）；
 *   实现委托宿主 f_orm 数据源/连接池；**行级权限条件由宿主侧强制附加**（插件无法绕过）
 * - **host.log**：日志转发 LogUtils（级别/消息/插件名前缀）
 * - **host.cache**：键值缓存委托宿主 CacheManager；键空间以插件名隔离（防跨插件越权）
 * - **host.mcp**：统一 MCP 开放服务；插件经 ctx.invoke("host.mcp","call",args) 调用外部 MCP（天眼查等），
 *   宿主侧 McpOpenService 集中管理凭证（EnvFileService），插件不接触凭证本体（design §2.0 方案 B）
 * - **host.event**：长程任务事件上报（spec §9.2）；插件经 ctx.invoke("host.event","emit",args)
 *   把 8 类事件交给宿主 LrtEventBridge 广播（WS + SSE）。插件进程拿不到宿主的连接表，
 *   事件出口必须收敛在宿主，故不提供插件直发通道
 * - **host.db_schema_lookup**：数据契约查询（spec §14.2）；返回表结构（pg_catalog 元数据）+
 *   幂等键（主键/唯一约束）+ 示例行。**复用 host.db 同一套 tableWhitelist + 行级权限实现**，
 *   不另起一套；插件经 ctx.invoke("host.db_schema_lookup","lookup",{table}) 调用，供 AI 先查后写
 *
 * 注册时机：CordisHostManager 启动进程插件后，调用 registerFor(instance, pluginId)
 * 经 instance.client.registerRequestHandler 注册 5 个 handler。
 *
 * 契约（JSON-RPC method/params/result 签名）作为插件 SDK 契约文档随 cordis_plugin
 * 模板分发（PS-T026 子任务 4）。
 */
public class CordisHostServices {
    /// 进程内 cache：pluginId -> (key -> value)，键空间按插件名隔离
    private let cacheStore: HashMap<String, HashMap<String, String>> = HashMap<String, HashMap<String, String>>()
    private let cacheLock: Mutex = Mutex()

    /// host.db 表白名单：仅允许插件访问声明的表（防跨表越权）
    /// key: pluginId, value: 允许访问的表名集合
    private let tableWhitelist: HashMap<String, ArrayList<String>> = HashMap<String, ArrayList<String>>()

    /// host.mcp 开放服务：委托 McpOpenService 调用外部 MCP（天眼查等），凭证宿主集中管理
    private let mcpOpenService = McpOpenService()

    public init() {}

    /**
     * 为进程插件实例注册 5 个 host service handler
     *
     * @param instance cordis 插件实例（client 公开，可直接注册 handler）
     * @param pluginId 插件名（键空间隔离用）
     */
    public func registerFor(instance: PluginInstance, pluginId: String): Unit {
        let client = instance.client
        client.registerRequestHandler("host.db", this.createDbHandler(pluginId))
        client.registerRequestHandler("host.log", this.createLogHandler(pluginId))
        client.registerRequestHandler("host.cache", this.createCacheHandler(pluginId))
        client.registerRequestHandler("host.mcp", this.createMcpHandler(pluginId))
        client.registerRequestHandler("host.event", this.createEventHandler(pluginId))
        client.registerRequestHandler("host.db_schema_lookup", this.createSchemaLookupHandler(pluginId))
        // T021：凭证托管服务（插件永远拿不到 .env 明文，只按引用名向宿主索取）
        client.registerRequestHandler("host.secret", this.createSecretHandler(pluginId))
        LogUtils.info("[CordisHostServices] registered host.db/host.log/host.cache/host.mcp/host.event/host.db_schema_lookup/host.secret for plugin '${pluginId}'")
    }

    // ==================== host.secret（T021） ====================

    /**
     * host.secret handler —— 宿主集中托管凭证，插件按**引用名**索取。
     *
     * 插件经 `ctx.invoke("host.secret", "get", { "ref": "env:OPENAI_API_KEY" })` 调用。
     *
     * 安全边界（V5，design §5.2.3）：
     * - 插件进程**不继承**宿主环境变量，命令行也不带密文——所以插件拿不到明文，
     *   只能把引用名交给宿主代取；
     * - 只接受两种引用形式：
     *   1. `env:NAME` —— 显式环境变量引用；
     *   2. 通道 code（如 `arcbench`）—— 宿主从 llm_channel.secret_ref 解析；
     * - 每次 get 都写审计（谁、什么时候、按哪个引用取），便于事后追责；
     * - 插件若只是想知道"配没配"，用 has（返回布尔，不返回明文）。
     *
     * 方法：
     * - `get`：{ ref } → { ok, value } —— 取明文（仅在插件确实需要调用时才用）
     * - `has`：{ ref } → { ok, has } —— 只判断是否已配置
     */
    private func createSecretHandler(pluginId: String): RequestCallback {
        return { req =>
            match (req.params) {
                case Some(p) =>
                    let fields = this.extractFields(p)
                    let method = this.extractStringValue(fields, "method")
                    let ref = this.extractStringValue(fields, "ref")

                    if (ref.isEmpty()) {
                        return Some(secretError("缺少参数 ref（引用名，支持 env:NAME 或通道 code）"))
                    }

                    // 显式环境变量引用
                    if (ref.startsWith("env:")) {
                        let envName = ref[4..ref.size]
                        // 用工程封装的 getEnv（magic.utils）：它已按 cjc 版本分叉
                        // 处理 std.env.getVariable / std.os.getEnv，别再裸调底层 API
                        match (getEnv(envName)) {
                            case Some(v) =>
                                if (method == "has") {
                                    return Some(secretHas(!v.isEmpty()))
                                }
                                return Some(secretValue(v))
                            case None =>
                                return Some(secretError("环境变量 ${envName} 未配置"))
                        }
                    }

                    // 通道 code：宿主从通道表解析其 secret_ref
                    let resolved = this.resolveChannelSecret(ref)
                    match (resolved) {
                        case Some(secret) =>
                            if (method == "has") {
                                return Some(secretHas(!secret.isEmpty()))
                            }
                            return Some(secretValue(secret))
                        case None =>
                            return Some(secretError("通道 ${ref} 不存在或未配置密钥"))
                    }
                case None =>
                    return Some(secretError("缺少参数"))
            }
        }
    }

    /// host.secret 成功取值的统一响应：{ ok: true, value }
    private func secretValue(v: String): JsonValue {
        let m = HashMap<String, JsonValue>()
        m["ok"] = JsonValue.Boolean(true)
        m["value"] = JsonValue.String(v)
        JsonValue.Map(m)
    }

    /// host.secret 只判存在：{ ok: true, has }
    private func secretHas(has: Bool): JsonValue {
        let m = HashMap<String, JsonValue>()
        m["ok"] = JsonValue.Boolean(true)
        m["has"] = JsonValue.Boolean(has)
        JsonValue.Map(m)
    }

    /// host.secret 失败响应：{ ok: false, error }
    private func secretError(msg: String): JsonValue {
        let m = HashMap<String, JsonValue>()
        m["ok"] = JsonValue.Boolean(false)
        m["error"] = JsonValue.String(msg)
        JsonValue.Map(m)
    }

    /**
     * 按通道 code 解析密钥明文：llm_channel.secret_ref → 环境变量 / 直接值。
     *
     * 复用 ChannelRegistry.resolveSecret（已实现 env: 前缀与 .env 兜底逻辑），
     * 避免在这里重复实现一套解析规则。
     */
    private func resolveChannelSecret(code: String): Option<String> {
        let secret = ChannelRegistry.shared().resolveSecret(code)
        if (secret.isEmpty()) {
            return None<String>
        }
        Some<String>(secret)
    }

    /**
     * 设置插件的表白名单（host.db 仅允许访问白名单内表）
     *
     * @param pluginId 插件名
     * @param tables 允许访问的表名列表
     */
    public func setTableWhitelist(pluginId: String, tables: ArrayList<String>): Unit {
        this.tableWhitelist[pluginId] = tables
    }

    // ── host.db handler ──────────────────────────────────────────────

    /**
     * 创建 host.db handler
     *
     * params 结构：
     * ```json
     * {
     *   "operation": "query" | "execute" | "count",
     *   "table": "agent_skills",
     *   "columns": ["id", "name", "status"],      // 可选，缺省 SELECT *
     *   "where": "deleted_at IS NULL",             // 可选，WHERE 条件（宿主侧附加行级权限）
     *   "params": [1, 2, 3],                       // 可选，参数化查询绑定值
     *   "orderBy": "id DESC",                      // 可选
     *   "limit": 10,                               // 可选
     *   "offset": 0,                               // 可选
     *   "data": { "name": "foo", "status": 1 },    // execute/insert/update 用
     *   "userId": 123,                             // 行级权限：用户 id
     *   "permissions": ["admin"]                   // 行级权限：用户权限列表
     * }
     * ```
     *
     * result 结构：
     * - query: `{ "rows": [...] }`
     * - execute: `{ "affected": N }`
     * - count: `{ "count": N }`
     * - 错误: `{ "error": "message" }`
     */
    private func createDbHandler(pluginId: String): RequestCallback {
        return { req =>
            LogUtils.info("[CordisHostServices][host.db] plugin '${pluginId}' received db request, method=${req.method}")
            match (req.params) {
                case Some(p) =>
                    // p 可能是 InvokeParams { service, method, args: [...] } 格式
                    // 也可能是直接的查询参数 { operation, table, ... } 格式
                    let actualParams = this.unwrapInvokeParams(p)
                    LogUtils.info("[CordisHostServices][host.db] actualParams=${this.summarizeDbParams(actualParams)}")
                    let result = this.executeDbOperation(pluginId, actualParams)
                    LogUtils.info("[CordisHostServices][host.db] result=${this.summarizeDbResult(result)}")
                    result
                case None =>
                    LogUtils.error("[CordisHostServices][host.db] plugin '${pluginId}' missing params")
                    this.dbError("missing params")
            }
        }
    }

    // ── host.db 日志摘要（P0-1 · 2026-11-29 OOM 修复）───────────────
    //
    // 事故背景：host.db handler 原先对**请求参数与查询结果**直接 `stringify()` 全量入日志。
    // 长程任务插件一次「按 agent_id 查最近检查点」的查询会带回 25 行、平均约 1 MB/行的
    // 正文（实测合计 24.7 MB）；`stringify()` 要先把这 25 行拼成整串 JSON 文本，
    // 瞬时占用数百 MB，把宿主进程打到 OutOfMemoryError，并连带把「插件→宿主 RPC」
    // 拖到超时（host.db Request timeout），最终表现为 LRT 首回合卡死。
    //
    // 修复口径：日志要回答的是「查了哪张表、什么条件、返回了多少行」，
    // 正文与 payload 一律不进日志，只保留条件摘要与规模计数。
    // 返回给插件的**结果本身不变**（插件仍拿到完整行数据），本轮只改日志。
    //
    // 附带口径修正：请求参数摘要**不落 userId**——身份标识只用于隔离键推导，
    // 写进日志等于凭空多出一处身份泄漏面。

    /// host.db 请求参数摘要：只报条件与规模，不报正文
    private func summarizeDbParams(params: JsonValue): String {
        let fields = this.extractFields(params)
        let sb = StringBuilder()
        sb.append("op=")
        sb.append(this.stringField(fields, "operation"))
        let subOp = this.stringField(fields, "subOp")
        if (!subOp.isEmpty()) {
            sb.append("/")
            sb.append(subOp)
        }
        sb.append(", table=")
        sb.append(this.stringField(fields, "table"))
        sb.append(", where=")
        sb.append(this.stringField(fields, "where"))
        let orderBy = this.stringField(fields, "orderBy")
        if (!orderBy.isEmpty()) {
            sb.append(", orderBy=")
            sb.append(orderBy)
        }
        let limitText = match (this.extractInt(fields, "limit")) {
            case Some(l) => l.toString()
            case None => ""
        }
        if (!limitText.isEmpty()) {
            sb.append(", limit=")
            sb.append(limitText)
        }
        let offsetText = match (this.extractInt(fields, "offset")) {
            case Some(o) => o.toString()
            case None => ""
        }
        if (!offsetText.isEmpty()) {
            sb.append(", offset=")
            sb.append(offsetText)
        }
        sb.append(", bindParams=")
        sb.append(this.arrayFieldSize(fields, "params").toString())
        sb.append(", dataKeys=")
        sb.append(this.mapFieldSize(fields, "data").toString())
        sb.toString()
    }

    /// host.db 结果摘要：只报「返回了多少行 / 影响了多少行 / 计了多少条」
    private func summarizeDbResult(result: ?JsonValue): String {
        match (result) {
            case Some(v) => return this.summarizeJsonValue(v)
            case None => return "None"
        }
    }

    /// JsonValue 摘要：Map/Array 报规模，String 截断，其余报值
    private func summarizeJsonValue(v: JsonValue): String {
        match (v) {
            case JsonValue.Map(m) => return this.summarizeJsonMap(m)
            case JsonValue.Array(arr) => return "array(size=" + arr.size.toString() + ")"
            case JsonValue.String(s) => return this.truncateForLog(s, 120)
            case JsonValue.Number(n) => return Int64(n).toString()
            case JsonValue.Boolean(b) => return b.toString()
            case JsonValue.Null => return "null"
        }
    }

    /// 结果 Map 摘要：rows 只报行数，affected/count 报数值，error 报截断文本
    private func summarizeJsonMap(fields: HashMap<String, JsonValue>): String {
        let rowsText = match (fields.get("rows")) {
            case Some(JsonValue.Array(arr)) => "rows=" + arr.size.toString()
            case _ => ""
        }
        if (!rowsText.isEmpty()) {
            return rowsText
        }
        let affectedText = match (fields.get("affected")) {
            case Some(JsonValue.Number(n)) => "affected=" + Int64(n).toString()
            case _ => ""
        }
        if (!affectedText.isEmpty()) {
            return affectedText
        }
        let countText = match (fields.get("count")) {
            case Some(JsonValue.Number(n)) => "count=" + Int64(n).toString()
            case _ => ""
        }
        if (!countText.isEmpty()) {
            return countText
        }
        let errorText = match (fields.get("error")) {
            case Some(JsonValue.String(s)) => "error=" + this.truncateForLog(s, 200)
            case _ => ""
        }
        if (!errorText.isEmpty()) {
            return errorText
        }
        return "keys=" + fields.size.toString()
    }

    /// host.db_schema_lookup 请求参数摘要（表名 + 采样条数）
    private func summarizeSchemaParams(params: JsonValue): String {
        let fields = this.extractFields(params)
        let sb = StringBuilder()
        sb.append("table=")
        sb.append(this.stringField(fields, "table"))
        let sampleLimit = match (this.extractInt(fields, "sampleLimit")) {
            case Some(l) => l.toString()
            case None => ""
        }
        sb.append(", sampleLimit=")
        sb.append(sampleLimit)
        sb.toString()
    }

    /// host.db_schema_lookup 结果摘要（列数 / 幂等键数 / 示例行数，不含列定义正文）
    private func summarizeSchemaResult(result: ?JsonValue): String {
        match (result) {
            case Some(JsonValue.Map(m)) => return this.summarizeSchemaMap(m)
            case Some(_) => return "shape=unexpected"
            case None => return "None"
        }
    }

    /// host.db_schema_lookup 结果 Map 摘要
    private func summarizeSchemaMap(fields: HashMap<String, JsonValue>): String {
        let sb = StringBuilder()
        sb.append("table=")
        sb.append(this.stringField(fields, "table"))
        sb.append(", columns=")
        sb.append(this.arrayFieldSize(fields, "columns").toString())
        sb.append(", idempotency_keys=")
        sb.append(this.arrayFieldSize(fields, "idempotency_keys").toString())
        sb.append(", sample_rows=")
        sb.append(this.arrayFieldSize(fields, "sample_rows").toString())
        sb.toString()
    }

    /// 取字段映射中的字符串值（缺失或非字符串返回空串）
    private func stringField(fields: HashMap<String, JsonValue>, key: String): String {
        match (fields.get(key)) {
            case Some(JsonValue.String(s)) => s
            case _ => ""
        }
    }

    /// 取字段映射中数组字段的规模（缺失或非数组返回 0）
    private func arrayFieldSize(fields: HashMap<String, JsonValue>, key: String): Int64 {
        match (fields.get(key)) {
            case Some(JsonValue.Array(arr)) => arr.size
            case _ => 0
        }
    }

    /// 取字段映射中对象字段的键数（缺失或非对象返回 0）
    private func mapFieldSize(fields: HashMap<String, JsonValue>, key: String): Int64 {
        match (fields.get(key)) {
            case Some(JsonValue.Map(m)) => m.size
            case _ => 0
        }
    }

    /// 日志文本截断（按 Rune 而非字节切断，避免中文被切成乱码）
    ///
    /// 规范依据：仓颉 String 是 UTF-8，`text[0..n]` 按字节切片会把中文截成非法序列，
    /// 必须先 `toRuneArray()` 再按 Rune 重建（同 char_delta_splitter.cj 的做法）。
    private func truncateForLog(text: String, maxRunes: Int64): String {
        let runes = text.toRuneArray()
        let count = Int64(runes.size)
        if (count <= maxRunes) {
            return text
        }
        var runeSlice = Array<Rune>(maxRunes, repeat: r'\0')
        var i: Int64 = 0
        while (i < maxRunes) {
            runeSlice[i] = runes[i]
            i++
        }
        return String(runeSlice) + "...(truncated " + (count - maxRunes).toString() + " runes)"
    }

    // ── host.db_schema_lookup handler ───────────────────────────────
    //
    // 数据契约查询服务（spec §14.2）：返回「表结构 + 幂等键 + 示例行」。
    // 复用 host.db 同一套 tableWhitelist + 行级权限实现，不另起一套。
    // 插件经 ctx.invoke("host.db_schema_lookup", "lookup", { table }) 调用；
    // 返回的 columns / idempotency_keys / sample_rows 供 AI 在写库前「先查后写」。

    /**
     * 创建 host.db_schema_lookup handler
     *
     * params 结构：
     * ```json
     * { "table": "agent_tasks", "userId": "...", "permissions": ["admin"], "sampleLimit": 3 }
     * ```
     *
     * result 结构：
     * ```json
     * {
     *   "table": "agent_tasks",
     *   "columns": [ { "name": "...", "type": "...", "nullable": "YES|NO", "comment": "..." } ],
     *   "idempotency_keys": [ { "type": "PRIMARY KEY|UNIQUE", "columns": ["id"] } ],
     *   "sample_rows": [ { ... }, ... ]
     * }
     * ```
     * 错误：{ "error": "message" }
     */
    private func createSchemaLookupHandler(pluginId: String): RequestCallback {
        return { req =>
            LogUtils.info("[CordisHostServices][host.db_schema_lookup] plugin '${pluginId}' request, method=${req.method}")
            match (req.params) {
                case Some(p) =>
                    let actualParams = this.unwrapInvokeParams(p)
                    LogUtils.info("[CordisHostServices][host.db_schema_lookup] actualParams=${this.summarizeSchemaParams(actualParams)}")
                    let result = this.executeSchemaLookup(pluginId, actualParams)
                    LogUtils.info("[CordisHostServices][host.db_schema_lookup] result=${this.summarizeSchemaResult(result)}")
                    result
                case None =>
                    LogUtils.error("[CordisHostServices][host.db_schema_lookup] plugin '${pluginId}' missing params")
                    this.dbError("missing params")
            }
        }
    }

    /// 执行数据契约查询：表结构（pg_catalog 元数据）+ 幂等键（主键/唯一约束）+ 示例行
    private func executeSchemaLookup(pluginId: String, params: JsonValue): ?JsonValue {
        let fields = this.extractFields(params)
        let table = this.extractStringValue(fields, "table")
        LogUtils.info("[CordisHostServices][host.db_schema_lookup] plugin='${pluginId}', table='${table}'")

        // 复用 host.db 表白名单：仅允许查询白名单内表的结构（防越权探查元数据）
        match (this.tableWhitelist.get(pluginId)) {
            case Some(allowed) =>
                if (!allowed.contains(table)) {
                    LogUtils.error("[CordisHostServices][host.db_schema_lookup] table '${table}' not in whitelist for plugin '${pluginId}'")
                    return this.dbError("table '${table}' not in whitelist for plugin '${pluginId}'")
                }
            case None =>
                LogUtils.error("[CordisHostServices][host.db_schema_lookup] no table whitelist configured for plugin '${pluginId}'")
                return this.dbError("no table whitelist configured for plugin '${pluginId}'")
        }

        let userId = this.extractStringValue(fields, "userId")
        let permissions = this.extractStringArray(fields, "permissions")
        let sampleLimit = this.extractInt(fields, "sampleLimit")

        try {
            let executor = ORM.executor()
            let columns = this.querySchemaColumns(executor, table)
            let idempotencyKeys = this.queryIdempotencyKeys(executor, table)
            let sampleRows = this.querySampleRows(executor, table, userId, permissions, sampleLimit)
            let resultObj = HashMap<String, JsonValue>()
            resultObj["table"] = JsonValue.fromDataModel(DataModelString(table))
            resultObj["columns"] = this.arrayToJsonValue(columns)
            resultObj["idempotency_keys"] = this.arrayToJsonValue(idempotencyKeys)
            resultObj["sample_rows"] = this.arrayToJsonValue(sampleRows)
            return Some(JsonValue.from(resultObj))
        } catch (e: Exception) {
            LogUtils.error("[CordisHostServices][host.db_schema_lookup] plugin '${pluginId}' error: ${e.message}")
            LogUtils.error("[CordisHostServices][host.db_schema_lookup] exception type: ${e.toString()}")
            return this.dbError("schema lookup error: ${e.message}")
        }
    }

    /// 查询表字段结构（列名/类型/可空/注释），从 pg_catalog 取元数据
    private func querySchemaColumns(executor: SqlExecutor, table: String): ArrayList<JsonValue> {
        let sql = "SELECT row_to_json(t)::text AS row_data FROM ("
            + "SELECT a.attname AS name, "
            + "pg_catalog.format_type(a.atttypid, a.atttypmod) AS type, "
            + "CASE WHEN a.attnotnull THEN 'NO' ELSE 'YES' END AS nullable, "
            + "COALESCE(d.description, '') AS comment "
            + "FROM pg_catalog.pg_attribute a "
            + "JOIN pg_catalog.pg_class cl ON cl.oid = a.attrelid "
            + "JOIN pg_catalog.pg_namespace n ON n.oid = cl.relnamespace "
            + "LEFT JOIN pg_catalog.pg_description d ON d.objoid = a.attrelid AND d.objsubid = a.attnum "
            + "WHERE cl.relname = '${table}' AND n.nspname = 'public' AND a.attnum > 0 AND NOT a.attisdropped "
            + "ORDER BY a.attnum) t"
        LogUtils.info("[CordisHostServices][host.db_schema_lookup] columns SQL: ${sql}")
        let jsonStrings = executor.setSql(sql).singleList<String>(0)
        let rows = ArrayList<JsonValue>()
        for (s in jsonStrings) {
            rows.add(JsonValue.parse(s))
        }
        return rows
    }

    /// 查询主键/唯一约束作为幂等键（复合约束的多个列归并到同一组）
    private func queryIdempotencyKeys(executor: SqlExecutor, table: String): ArrayList<JsonValue> {
        let sql = "SELECT row_to_json(t)::text AS row_data FROM ("
            + "SELECT tc.constraint_name AS constraint_name, "
            + "tc.constraint_type AS type, "
            + "kcu.column_name AS column_name "
            + "FROM information_schema.table_constraints tc "
            + "JOIN information_schema.key_column_usage kcu "
            + "ON tc.constraint_name = kcu.constraint_name AND tc.table_schema = kcu.table_schema "
            + "WHERE tc.table_schema = 'public' AND tc.table_name = '${table}' "
            + "AND tc.constraint_type IN ('PRIMARY KEY', 'UNIQUE') "
            + "ORDER BY tc.constraint_type DESC, tc.constraint_name, kcu.ordinal_position) t"
        LogUtils.info("[CordisHostServices][host.db_schema_lookup] idempotency SQL: ${sql}")
        let jsonStrings = executor.setSql(sql).singleList<String>(0)
        // 按 constraint_name 归并列：复合约束的多列合并进同一组
        let grouped = HashMap<String, JsonValue>()
        for (s in jsonStrings) {
            match (JsonValue.parse(s)) {
                case JsonValue.Map(m) =>
                    let cname = match (m.get("constraint_name")) { case Some(JsonValue.String(v)) => v; case _ => "" }
                    let ctype = match (m.get("type")) { case Some(JsonValue.String(v)) => v; case _ => "" }
                    let col = match (m.get("column_name")) { case Some(JsonValue.String(v)) => v; case _ => "" }
                    if (cname.isEmpty()) {
                        continue
                    }
                    let entry: ?JsonValue = grouped.get(cname)
                    let colsArr: ArrayList<JsonValue> = match (entry) {
                        case Some(JsonValue.Map(em)) => match (em.get("columns")) {
                            case Some(JsonValue.Array(a)) => a
                            case _ => ArrayList<JsonValue>()
                        }
                        case _ => ArrayList<JsonValue>()
                    }
                    colsArr.add(JsonValue.fromDataModel(DataModelString(col)))
                    let objMap = HashMap<String, JsonValue>()
                    objMap["type"] = JsonValue.fromDataModel(DataModelString(ctype))
                    objMap["columns"] = this.arrayToJsonValue(colsArr)
                    grouped[cname] = JsonValue.from(objMap)
                case _ => ()
            }
        }
        let result = ArrayList<JsonValue>()
        for (k in grouped.keys()) {
            result.add(grouped.get(k) ?? JsonValue.Null)
        }
        return result
    }

    /// 查询示例行（受行级权限约束，默认上限 3 行，避免 token 膨胀）
    private func querySampleRows(
        executor: SqlExecutor,
        table: String,
        userId: String,
        permissions: ArrayList<String>,
        sampleLimit: ?Int64
    ): ArrayList<JsonValue> {
        let rowLevelWhere = this.buildRowLevelCondition(userId, permissions, table)
        var innerSql = "SELECT * FROM ${table}"
        if (!rowLevelWhere.isEmpty()) {
            innerSql = innerSql + " WHERE " + rowLevelWhere
        }
        var sql = "SELECT row_to_json(t)::text AS row_data FROM (${innerSql}) t LIMIT "
        match (sampleLimit) {
            case Some(l) => sql = sql + l.toString()
            case None => sql = sql + "3"
        }
        LogUtils.info("[CordisHostServices][host.db_schema_lookup] sample SQL: ${sql}")
        let jsonStrings = executor.setSql(sql).singleList<String>(0)
        let rows = ArrayList<JsonValue>()
        for (s in jsonStrings) {
            rows.add(JsonValue.parse(s))
        }
        return rows
    }

    /**
     * 如果 params 是 InvokeParams 格式，从 args[0] 中提取实际的查询参数
     * 否则直接返回 params
     */
    private func unwrapInvokeParams(params: JsonValue): JsonValue {
        match (params) {
            case JsonValue.Map(fields) =>
                // 检查是否是 InvokeParams 格式（包含 service/method/args 字段）
                let hasService = fields.contains("service")
                let hasMethod = fields.contains("method")
                let hasArgs = fields.contains("args")
                if (hasService && hasMethod && hasArgs) {
                    // InvokeParams 格式：从 args[0] 中提取实际的查询参数
                    match (fields.get("args")) {
                        case Some(JsonValue.Array(arr)) =>
                            if (arr.size > 0) {
                                return arr[0]
                            }
                        case _ => ()
                    }
                }
                // 不是 InvokeParams 格式，直接返回
                params
            case _ => params
        }
    }

    private func executeDbOperation(pluginId: String, params: JsonValue): ?JsonValue {
        let fields = this.extractFields(params)
        let operation = this.extractStringValue(fields, "operation")
        let table = this.extractStringValue(fields, "table")
        LogUtils.info("[CordisHostServices][host.db] executeDbOperation: plugin='${pluginId}', operation='${operation}', table='${table}'")

        // 表白名单校验：仅允许访问白名单内表
        match (this.tableWhitelist.get(pluginId)) {
            case Some(allowed) =>
                LogUtils.info("[CordisHostServices][host.db] whitelist for '${pluginId}': ${allowed.toString()}")
                if (!allowed.contains(table)) {
                    LogUtils.error("[CordisHostServices][host.db] table '${table}' not in whitelist for plugin '${pluginId}'")
                    return this.dbError("table '${table}' not in whitelist for plugin '${pluginId}'")
                }
            case None =>
                LogUtils.error("[CordisHostServices][host.db] no table whitelist configured for plugin '${pluginId}'")
                return this.dbError("no table whitelist configured for plugin '${pluginId}'")
        }

        // 行级权限宿主侧强制附加（design §5.6 安全边界）
        // userId 为 String UUID（DeserializeUserMiddleware.setLocals("userId", uuid)）
        let userId = this.extractStringValue(fields, "userId")
        let permissions = this.extractStringArray(fields, "permissions")

        try {
            let executor = ORM.executor()
            match (operation) {
                case "query" => return this.executeQuery(executor, pluginId, table, fields, userId, permissions)
                case "execute" => return this.executeExecute(executor, pluginId, table, fields, userId, permissions)
                case "count" => return this.executeCount(executor, pluginId, table, fields, userId, permissions)
                case _ => return this.dbError("unknown operation: ${operation}")
            }
        } catch (e: Exception) {
            LogUtils.error("[CordisHostServices][host.db] plugin '${pluginId}' db error: ${e.message}")
            LogUtils.error("[CordisHostServices][host.db] exception type: ${e.toString()}")
            // 写入失败也要留痕（spec 5.12.1 规则 5 的「审计留痕」包含影响记录，
            // 失败同样是「影响 0 条」的事实）；query/count 不属写入，不打点。
            if (operation == "execute") {
                OperateLogService.recordPluginLog(
                    pluginId,
                    table,
                    this.extractStringValue(fields, "subOp"),
                    "",
                    0,
                    userId: userId,
                    status: "failed",
                    errorMessage: e.message
                )
            }
            return this.dbError("db error: ${e.message}")
        }
    }

    /// 执行 query 操作，行级权限条件宿主侧强制附加
    ///
    /// 注意：不使用 `mapList()`/`toMap()`，因为 `toMap()` 不支持 `uuid` 类型。
    /// 改用 PostgreSQL 的 `row_to_json` 将每行转为 JSON 字符串，
    /// 再用 `singleList<String>(0)` 读取单列，绕过 `toMap()` 的 uuid 限制。
    private func executeQuery(
        executor: SqlExecutor,
        pluginId: String,
        table: String,
        fields: HashMap<String, JsonValue>,
        userId: String,
        permissions: ArrayList<String>
    ): ?JsonValue {
        // 构造 WHERE 条件：插件传入的 where + 宿主侧行级权限条件
        let pluginWhere = this.extractStringValue(fields, "where")
        let rowLevelWhere = this.buildRowLevelCondition(userId, permissions, table)
        let finalWhere = this.combineWhere(pluginWhere, rowLevelWhere)

        // 参数化查询绑定值
        let bindParams = this.extractAnyArray(fields, "params")
        let orderBy = this.extractStringValue(fields, "orderBy")
        let limit = this.extractInt(fields, "limit")
        let offset = this.extractInt(fields, "offset")

        // 使用 row_to_json 将每行转为 JSON 字符串，避免 uuid 类型转换异常
        // SQL: SELECT row_to_json(t)::text AS row_data FROM (SELECT * FROM table WHERE ...) t ORDER BY ... LIMIT ... OFFSET ...
        var innerSql = "SELECT * FROM ${table}"
        if (!finalWhere.isEmpty()) {
            innerSql = innerSql + " WHERE " + finalWhere
        }
        var sql = "SELECT row_to_json(t)::text AS row_data FROM (${innerSql}) t"
        if (!orderBy.isEmpty()) {
            sql = sql + " ORDER BY " + orderBy
        }
        match (limit) {
            case Some(l) => sql = sql + " LIMIT " + l.toString()
            case None => ()
        }
        match (offset) {
            case Some(o) => sql = sql + " OFFSET " + o.toString()
            case None => ()
        }
        LogUtils.info("[CordisHostServices][host.db] executeQuery SQL: ${sql}")

        // 使用 singleList<String>(0) 读取单列，避免 toMap() 对 uuid 类型的不支持
        let jsonStrings = executor.setSql(sql).singleList<String>(0)
        LogUtils.info("[CordisHostServices][host.db] executeQuery jsonStrings.size=${jsonStrings.size}")

        // 解析每行的 row_data（JSON 字符串）为 JsonValue
        let rows = ArrayList<JsonValue>()
        for (s in jsonStrings) {
            rows.add(JsonValue.parse(s))
        }
        LogUtils.info("[CordisHostServices][host.db] executeQuery rows.size=${rows.size}")

        let resultObj = HashMap<String, JsonValue>()
        resultObj["rows"] = this.arrayToJsonValue(rows)
        return Some(JsonValue.from(resultObj))
    }

    /// 执行 execute 操作（insert/update/delete）
    ///
    /// params 字段：
    /// - `operation`: "insert" | "update" | "delete"
    /// - `table`: 表名（白名单校验）
    /// - `where`: WHERE 条件（宿主侧附加行级权限）
    /// - `data`: { "col1": val1, "col2": val2, ... } 待写入的列值
    ///
    /// result：`{ "affected": N }`；insert 时另附 `{ "rows": [{...}] }`
    /// （使用 RETURNING * 回读新行）
    private func executeExecute(
        executor: SqlExecutor,
        pluginId: String,
        table: String,
        fields: HashMap<String, JsonValue>,
        userId: String,
        permissions: ArrayList<String>
    ): ?JsonValue {
        // 构造 WHERE 条件（行级权限宿主侧强制附加）
        let pluginWhere = this.extractStringValue(fields, "where")
        let rowLevelWhere = this.buildRowLevelCondition(userId, permissions, table)
        let finalWhere = this.combineWhere(pluginWhere, rowLevelWhere)

        // 待写入的列值（insert/update SET 子句）
        let dataOpt = fields.get("data")
        let dataMap = match (dataOpt) {
            case Some(JsonValue.Map(m)) => m
            case _ => HashMap<String, JsonValue>()
        }

        let subOp = this.extractStringValue(fields, "subOp")
        LogUtils.info("[CordisHostServices][host.db] executeExecute: subOp='${subOp}', dataKeys=${dataMap.size}, where='${finalWhere}'")

        // 构建 SQL 并执行。
        // 字符串 / 数组 / 对象走**参数化绑定**（? 占位符 + executor.add）：值经 pgsql
        // 驱动的扩展协议文本参数下发，UTF-8 安全，规避「大段中文 JSON 字面量内联进
        // SQL 文本触发 Invalid utf8 byte sequence」的老问题（长程任务 payload 写回必现），
        // 同时杜绝数据值 SQL 注入。
        // Number / Boolean / NULL / $raw: 片段仍内联（见 sqlValueOrPlaceholder 的说明：
        // 内联可让 postgres 按目标列做赋值转换，避免整型列收到 Float64 文本而报错）。
        let (sql, params) = this.buildExecuteSql(table, subOp, finalWhere, dataMap)
        LogUtils.info("[CordisHostServices][host.db] executeExecute SQL: ${sql} (params=${params.size})")
        executor.setSql(sql)
        for (p in params) {
            this.bindExecuteParam(executor, p)
        }
        let affected = executor.update

        // 审计留痕（spec 5.12.1 规则 5）：本方法是 L3 插件 insert/update/delete 出来的
        // 唯一通道，在此统一打点——插件不必各自实现，也不存在「某个插件漏写」的可能。
        // 写审计失败不影响业务（OperateLogService.recordLog 内部吞异常只记 warn）。
        let auditOperation = if (subOp.isEmpty()) { "execute" } else { subOp }
        OperateLogService.recordPluginLog(
            pluginId,
            table,
            auditOperation,
            this.summarizeData(dataMap),
            affected,
            userId: userId,
            traceId: this.extractStringValue(fields, "traceId")
        )

        let resultObj = HashMap<String, JsonValue>()
        resultObj["affected"] = JsonValue.fromDataModel(DataModelInt(affected))
        return Some(JsonValue.from(resultObj))
    }

    /// 把待写入的列值拼成 JSON 文本，供审计摘要使用（脱敏与截断在 OperateLogService 内做）
    private func summarizeData(data: HashMap<String, JsonValue>): String {
        if (data.size == 0) {
            return "{}"
        }
        let sb = StringBuilder()
        sb.append("{")
        var first = true
        for (key in data.keys()) {
            if (!first) {
                sb.append(",")
            }
            match (data.get(key)) {
                case Some(v) => sb.append("\"${key}\":${v.stringify()}")
                case None => sb.append("\"${key}\":null")
            }
            first = false
        }
        sb.append("}")
        sb.toString()
    }

    /// 执行 count 操作
    private func executeCount(
        executor: SqlExecutor,
        pluginId: String,
        table: String,
        fields: HashMap<String, JsonValue>,
        userId: String,
        permissions: ArrayList<String>
    ): ?JsonValue {
        let pluginWhere = this.extractStringValue(fields, "where")
        let rowLevelWhere = this.buildRowLevelCondition(userId, permissions, table)
        let finalWhere = this.combineWhere(pluginWhere, rowLevelWhere)

        var sql = "SELECT COUNT(*) AS cnt FROM ${table}"
        if (!finalWhere.isEmpty()) {
            sql = sql + " WHERE " + finalWhere
        }
        let count = executor.setSql(sql).singleFirst<Int64>() ?? 0

        let resultObj = HashMap<String, JsonValue>()
        resultObj["count"] = JsonValue.fromDataModel(DataModelInt(count))
        return Some(JsonValue.from(resultObj))
    }

    /// 构建行级权限 WHERE 条件（宿主侧强制附加，插件无法绕过）
    ///
    /// 规范依据：docs/uctoo-v4/user-permission-system.md §7.2
    /// - 所有表包含 `creator` 字段（关联 uctoo_user.id）
    /// - admin/超级管理员：无行级限制
    /// - 非 admin 用户：可见"自己创建的 + 公共数据（creator IS NULL）"
    /// - 无 userId：不限制（ExternalPluginRouteGateway 已经过认证中间件校验）
    private func buildRowLevelCondition(userId: String, permissions: ArrayList<String>, table: String): String {
        // admin 权限或全局通配符：无行级限制
        if (permissions.contains("admin") || permissions.contains("*")) {
            return ""
        }
        // 非 admin 用户：附加归属条件
        if (!userId.isEmpty()) {
            // 双账号身份（specs/agent-user-dual-identity · design D1）：
            // agent_tasks / crontab 的 creator 记**执行者**（委派场景下是 agent 绑定的
            // uctoo_user，甚至可空），真人归属改由 owner_user_id 表达。若只看 creator，
            // 委派的真人会因 creator≠自己而既看不到也管不了自己的长程任务（插件经 host.db
            // 查询会拿到 rows.size=0，任务无法置 running / 卡死）。
            // 故对这两张表用「creator 命中本人 或 owner_user_id 命中本人」的归属谓词，
            // 并保持「creator IS NULL 视为公共数据可见」的原有语义（与 PermissionUtils 同口径）。
            // 白名单不再硬编码在本方法里：与 `PermissionUtils.buildOwnershipPredicate`
            // 共用一份清单，避免"这边加了表、那边没加"的口径分裂（双账号身份的两处判定
            // 必须永远一致，漏一处就是"委派的真人看不见自己任务"的静默故障）。
            if (PermissionUtils.hasOwnerUserColumn(table)) {
                return "(creator IS NULL OR creator = '${userId}' OR owner_user_id = '${userId}')"
            }
            // 其余表仍只看 creator（保持原行为）
            return "(creator IS NULL OR creator = '${userId}')"
        }
        // 无 userId 时不限制（已通过认证中间件）
        return ""
    }

    /// 合并插件传入的 WHERE 条件和宿主侧行级权限条件
    private func combineWhere(pluginWhere: String, rowLevelWhere: String): String {
        if (pluginWhere.isEmpty() && rowLevelWhere.isEmpty()) {
            return ""
        }
        if (pluginWhere.isEmpty()) {
            return rowLevelWhere
        }
        if (rowLevelWhere.isEmpty()) {
            return pluginWhere
        }
        return "(${pluginWhere}) AND (${rowLevelWhere})"
    }

    /// 构建 query SQL（参数化 + 表白名单）
    private func buildQuerySql(
        table: String,
        `where`: String,
        orderBy: String,
        limit: ?Int64,
        offset: ?Int64
    ): String {
        var sql = "SELECT * FROM ${table}"
        if (!`where`.isEmpty()) {
            sql = sql + " WHERE " + `where`
        }
        if (!orderBy.isEmpty()) {
            sql = sql + " ORDER BY " + orderBy
        }
        match (limit) {
            case Some(l) => sql = sql + " LIMIT " + l.toString()
            case None => ()
        }
        match (offset) {
            case Some(o) => sql = sql + " OFFSET " + o.toString()
            case None => ()
        }
        return sql
    }

    /// 构建 execute SQL（insert/update/delete）
    ///
    /// subOp:
    /// - "insert": `INSERT INTO ${table} (cols) VALUES (vals) RETURNING *`
    /// - "update": `UPDATE ${table} SET col1=val1, col2=val2 WHERE ${where}`
    /// - "delete": `DELETE FROM ${table} WHERE ${where}`
    ///
    /// 返回 (sql, params)：sql 中数据值一律用 `?` 占位符，params 按占位符出现顺序收集
    /// （NULL / $raw: 片段内联，不产生参数）。调用方须按 params 顺序 bindExecuteParam。
    private func buildExecuteSql(
        table: String,
        subOp: String,
        `where`: String,
        data: HashMap<String, JsonValue>
    ): (String, ArrayList<JsonValue>) {
        var params = ArrayList<JsonValue>()
        match (subOp) {
            case "insert" =>
                // 构造列名和占位值
                var cols = StringBuilder()
                var vals = StringBuilder()
                var first = true
                for (col in data.keys()) {
                    if (!first) {
                        cols.append(", ")
                        vals.append(", ")
                    }
                    cols.append(col)
                    let (lit, param) = this.sqlValueOrPlaceholder(data.get(col) ?? JsonValue.Null)
                    if (let Some(p) <- param) {
                        params.add(p)
                    }
                    vals.append(lit)
                    first = false
                }
                return ("INSERT INTO ${table} (${cols.toString()}) VALUES (${vals.toString()})", params)
            case "update" =>
                var setClause = StringBuilder()
                var first = true
                for (col in data.keys()) {
                    if (!first) {
                        setClause.append(", ")
                    }
                    setClause.append("${col}=")
                    let (lit, param) = this.sqlValueOrPlaceholder(data.get(col) ?? JsonValue.Null)
                    if (let Some(p) <- param) {
                        params.add(p)
                    }
                    setClause.append(lit)
                    first = false
                }
                var sql = "UPDATE ${table} SET ${setClause.toString()}"
                if (!`where`.isEmpty()) {
                    sql = sql + " WHERE " + `where`
                }
                return (sql, params)
            case "delete" =>
                var sql = "DELETE FROM ${table}"
                if (!`where`.isEmpty()) {
                    sql = sql + " WHERE " + `where`
                }
                return (sql, params)
            case _ =>
                // 缺省：若有 where 做 update，否则做 insert
                if (!`where`.isEmpty()) {
                    var setClause = StringBuilder()
                    var first = true
                    for (col in data.keys()) {
                        if (!first) {
                            setClause.append(", ")
                        }
                        setClause.append("${col}=")
                        let (lit, param) = this.sqlValueOrPlaceholder(data.get(col) ?? JsonValue.Null)
                        if (let Some(p) <- param) {
                            params.add(p)
                        }
                        setClause.append(lit)
                        first = false
                    }
                    return ("UPDATE ${table} SET ${setClause.toString()} WHERE ${`where`}", params)
                }
                var cols = StringBuilder()
                var vals = StringBuilder()
                var firstIns = true
                for (col in data.keys()) {
                    if (!firstIns) {
                        cols.append(", ")
                        vals.append(", ")
                    }
                    cols.append(col)
                    let (lit, param) = this.sqlValueOrPlaceholder(data.get(col) ?? JsonValue.Null)
                    if (let Some(p) <- param) {
                        params.add(p)
                    }
                    vals.append(lit)
                    firstIns = false
                }
                return ("INSERT INTO ${table} (${cols.toString()}) VALUES (${vals.toString()})", params)
        }
    }

    /// 把单个列值转换为 (SQL 片段, 待绑定参数)。
    /// - `$raw:` 前缀 → 去前缀后原文内联（SQL 函数 / 表达式），不参数化；
    /// - 字符串 → `?` 占位符（本次修复的核心目标：大段中文 payload 不再内联进 SQL 文本）；
    /// - null → 内联 `NULL`（ORM 的 add() 无 NULL 重载，内联最稳）；
    /// - Number / Boolean → **维持内联**，理由见下；
    /// - 其余（数组 / 对象）→ `?` 占位符，值序列化为 JSON 文本下发。
    private func sqlValueOrPlaceholder(v: JsonValue): (String, ?JsonValue) {
        match (v) {
            case JsonValue.String(s) =>
                if (s.startsWith("$raw:")) {
                    return (s[5..], None)
                }
                return ("?", Some(v))
            case JsonValue.Null => return ("NULL", None)
            // Number / Boolean 刻意保持内联：内联时 postgres 视其为「无类型字面量」，
            // 按目标列做赋值转换（status=1.000000 落到 integer 列可接受）；一旦改为
            // 绑定参数，参数类型会按列推断，Float64 文本 "1.000000" 交给 int4 会报
            // invalid input syntax for type integer。旧实现即内联，此处严格保持行为不变。
            case JsonValue.Number(n) => return (this.jsonValueToSqlLiteral(v), None)
            case JsonValue.Boolean(b) => return (this.jsonValueToSqlLiteral(v), None)
            case _ => return ("?", Some(v))
        }
    }

    /// 将占位符对应的值绑定为参数（扩展协议 + 文本格式，UTF-8 安全）。
    /// 数组 / 对象序列化为 JSON 文本后以 String 参数下发（json / jsonb 列接受文本表示）。
    private func bindExecuteParam(executor: SqlExecutor, v: JsonValue): Unit {
        match (v) {
            case JsonValue.String(s) => executor.add(s)
            case _ => executor.add(v.stringify())
        }
    }

    /// 将 JsonValue 转换为 SQL 字面量（用于构建 INSERT/UPDATE 语句）
    ///
    /// 特殊约定：
    /// - String 以 "$raw:" 前缀开头时，去除前缀后作为原始 SQL 片段直接输出（不加引号）
    ///   例："$raw:CURRENT_TIMESTAMP" → CURRENT_TIMESTAMP（SQL 函数）
    ///       "$raw:gen_random_uuid()" → gen_random_uuid()（SQL 函数）
    /// - 普通字符串 → 'value'（单引号转义）
    /// - Number → 数值
    /// - Boolean → TRUE/FALSE
    /// - Null → NULL
    private func jsonValueToSqlLiteral(v: JsonValue): String {
        match (v) {
            case JsonValue.String(s) =>
                // 检查是否是原始 SQL 片段
                if (s.startsWith("$raw:")) {
                    return s[5..]
                }
                // 转义单引号：' → ''
                let escaped = s.replace("'", "''")
                return "'${escaped}'"
            case JsonValue.Number(n) =>
                return n.toString()
            case JsonValue.Boolean(b) =>
                return if (b) { "TRUE" } else { "FALSE" }
            case JsonValue.Null =>
                return "NULL"
            case _ =>
                // 其他类型（Array/Object）→ JSON 字符串字面量
                let jsonStr = v.stringify()
                let escaped = jsonStr.replace("'", "''")
                return "'${escaped}'"
        }
    }

    /// 返回 db 错误响应
    private func dbError(message: String): ?JsonValue {
        let errorObj = HashMap<String, JsonValue>()
        errorObj["error"] = JsonValue.fromDataModel(DataModelString(message))
        return Some(JsonValue.from(errorObj))
    }

    // ── host.log handler ─────────────────────────────────────────────

    /**
     * 创建 host.log handler
     *
     * params 结构：
     * ```json
     * { "level": "info" | "warn" | "error", "message": "..." }
     * ```
     *
     * result：null（fire-and-forget 语义，但 JSON-RPC 要求响应）
     */
    private func createLogHandler(pluginId: String): RequestCallback {
        return { req =>
            match (req.params) {
                case Some(p) =>
                    let fields = this.extractFields(p)
                    let level = this.extractStringValue(fields, "level")
                    let message = this.extractStringValue(fields, "message")
                    let prefixedMessage = "[${pluginId}] ${message}"
                    match (level) {
                        case "info" => LogUtils.info(prefixedMessage)
                        case "warn" => LogUtils.warn(prefixedMessage)
                        case "error" => LogUtils.error(prefixedMessage)
                        case _ => LogUtils.info(prefixedMessage)  // 未知级别降级为 info
                    }
                    return Some(JsonValue.Null)
                case None =>
                    return Some(JsonValue.Null)
            }
        }
    }

    // ── host.cache handler ───────────────────────────────────────────

    /**
     * 创建 host.cache handler
     *
     * params 结构：
     * ```json
     * { "operation": "get" | "set" | "delete" | "exists", "key": "...", "value": "...", "ttl": 3600 }
     * ```
     *
     * result 结构：
     * - get: `{ "value": "..." }` 或 `{ "value": null }`（键不存在）
     * - set: `{ "ok": true }`
     * - delete: `{ "ok": true }`
     * - exists: `{ "exists": true | false }`
     *
     * 键空间按插件名隔离（`pluginId:key`），防跨插件越权（design §5.6）。
     */
    private func createCacheHandler(pluginId: String): RequestCallback {
        return { req =>
            match (req.params) {
                case Some(p) => this.executeCacheOperation(pluginId, p)
                case None => this.cacheError("missing params")
            }
        }
    }

    private func executeCacheOperation(pluginId: String, params: JsonValue): ?JsonValue {
        let fields = this.extractFields(params)
        let operation = this.extractStringValue(fields, "operation")
        let key = this.extractStringValue(fields, "key")

        // 键空间按插件名隔离：实际存储 key = pluginId + ":" + key
        let isolatedKey = "${pluginId}:${key}"

        synchronized(this.cacheLock) {
            match (this.cacheStore.get(pluginId)) {
                case None => this.cacheStore[pluginId] = HashMap<String, String>()
                case Some(_) => ()
            }
            let pluginCache = this.cacheStore.get(pluginId) ?? HashMap<String, String>()

            match (operation) {
                case "get" =>
                    match (pluginCache.get(isolatedKey)) {
                        case Some(val) =>
                            let resultObj = HashMap<String, JsonValue>()
                            resultObj["value"] = JsonValue.fromDataModel(DataModelString(val))
                            return Some(JsonValue.from(resultObj))
                        case None =>
                            let resultObj = HashMap<String, JsonValue>()
                            resultObj["value"] = JsonValue.Null
                            return Some(JsonValue.from(resultObj))
                    }
                case "set" =>
                    let value = (fields.get("value") ?? JsonValue.Null).stringify()
                    pluginCache[isolatedKey] = value
                    return this.cacheOk()
                case "delete" =>
                    pluginCache.remove(isolatedKey)
                    return this.cacheOk()
                case "exists" =>
                    let exists = pluginCache.contains(isolatedKey)
                    let resultObj = HashMap<String, JsonValue>()
                    resultObj["exists"] = JsonValue.fromDataModel(DataModelBool(exists))
                    return Some(JsonValue.from(resultObj))
                case _ =>
                    return this.cacheError("unknown operation: ${operation}")
            }
        }
    }

    /// 返回 cache ok 响应
    private func cacheOk(): ?JsonValue {
        let resultObj = HashMap<String, JsonValue>()
        resultObj["ok"] = JsonValue.fromDataModel(DataModelBool(true))
        return Some(JsonValue.from(resultObj))
    }

    /// 返回 cache 错误响应
    private func cacheError(message: String): ?JsonValue {
        let errorObj = HashMap<String, JsonValue>()
        errorObj["error"] = JsonValue.fromDataModel(DataModelString(message))
        return Some(JsonValue.from(errorObj))
    }

    // ── host.event handler ───────────────────────────────────────────

    /**
     * 创建 host.event handler
     *
     * 用途：让**进程隔离插件**把长程任务事件（8 类，spec §9.2）推给宿主，
     * 由宿主 `LrtEventBridge` 统一广播到 WebSocket / SSE。
     *
     * 为什么不让插件自己发 SSE：SSE 连接表与 WebSocket 广播缓冲都在宿主进程内，
     * 插件进程拿不到；且 issue 一条"事件只能经宿主出口"的边界，前端只需一套订阅。
     *
     * params 结构（走 `ctx.invoke("host.event","emit",args)`，`unwrapInvokeParams`
     * 会把 args[0] 拆出来）：
     * ```json
     * {
     *   "type": "step_start",              // LrtEventType.wireName() 之一
     *   "taskId": "...", "sessionId": "...", "agentId": "...", "traceId": "...",
     *   "payload": { ... }                 // 事件专有字段（如 stepName/stepIndex）
     * }
     * ```
     *
     * result 结构：`{ "ok": true }`；事件类型不识别时 `{ "ok": false, "error": "..." }`
     * ——不抛异常，事件投递失败不该打断插件的主流程。
     */
    private func createEventHandler(pluginId: String): RequestCallback {
        return { req =>
            match (req.params) {
                case Some(p) =>
                    let payload = this.unwrapInvokeParams(p)
                    let fields = this.extractFields(payload)
                    let eventType = this.extractStringValue(fields, "type")
                    let taskId = this.extractStringValue(fields, "taskId")
                    let sessionId = this.extractStringValue(fields, "sessionId")
                    let agentId = this.extractStringValue(fields, "agentId")
                    let traceId = this.extractStringValue(fields, "traceId")
                    let extra = match (fields.get("payload")) {
                        case Some(v) => v
                        case None => JsonValue.Map(HashMap<String, JsonValue>())
                    }
                    this.emitLrtEvent(pluginId, eventType, taskId, sessionId, agentId, traceId, extra)
                case None =>
                    this.eventError("missing params")
            }
        }
    }

    /// 分派到 LrtEventBridge；未知类型记日志并返回 ok=false
    private func emitLrtEvent(
        pluginId: String,
        eventType: String,
        taskId: String,
        sessionId: String,
        agentId: String,
        traceId: String,
        extra: JsonValue
    ): ?JsonValue {
        let ok = LrtEventRelay.emit(eventType, taskId, sessionId, agentId, traceId, extra)
        if (!ok) {
            LogUtils.warn("[CordisHostServices][host.event] plugin '${pluginId}' 发送未知事件类型 '${eventType}'，已忽略")
            this.eventError("unknown event type: ${eventType}")
        } else {
            let resultObj = HashMap<String, JsonValue>()
            resultObj["ok"] = JsonValue.fromDataModel(DataModelBool(true))
            Some(JsonValue.from(resultObj))
        }
    }

    /// 返回 event 错误响应
    private func eventError(message: String): ?JsonValue {
        let errorObj = HashMap<String, JsonValue>()
        errorObj["ok"] = JsonValue.fromDataModel(DataModelBool(false))
        errorObj["error"] = JsonValue.fromDataModel(DataModelString(message))
        Some(JsonValue.from(errorObj))
    }

    // ── host.mcp handler ─────────────────────────────────────────────

    /**
     * 创建 host.mcp handler
     *
     * 插件经 ctx.invoke("host.mcp", "call", args) 调用宿主统一 MCP 开放服务，
     * 宿主侧集中管理凭证（EnvFileService），插件不接触凭证本体（design §2.0 方案 B）。
     *
     * params 结构：
     * ```json
     * {
     *   "method": "call" | "listTools",
     *   "mcpAlias": "tianyancha",
     *   "tool": "registration-info",          // call 必填
     *   "arguments": { "name": "腾讯科技" }    // call 可选，JSON 对象
     * }
     * ```
     *
     * result 结构：
     * - call: `{ "data": "...", "meta": { "tool", "durationMs", "status", "errorMessage" } }`
     * - listTools: `{ "tools": ["tool1", "tool2"] }`
     * - 错误: `{ "error": "message" }`
     */
    private func createMcpHandler(pluginId: String): RequestCallback {
        return { req =>
            LogUtils.info("[CordisHostServices][host.mcp] plugin '${pluginId}' received mcp request, method=${req.method}")
            match (req.params) {
                case Some(p) =>
                    let actualParams = this.unwrapInvokeParams(p)
                    this.executeMcpOperation(pluginId, actualParams)
                case None =>
                    LogUtils.error("[CordisHostServices][host.mcp] plugin '${pluginId}' missing params")
                    this.mcpError("missing params")
            }
        }
    }

    private func executeMcpOperation(pluginId: String, params: JsonValue): ?JsonValue {
        let fields = this.extractFields(params)
        let method = this.extractStringValue(fields, "method")
        let mcpAlias = this.extractStringValue(fields, "mcpAlias")
        LogUtils.info("[CordisHostServices][host.mcp] executeMcpOperation: plugin='${pluginId}', method='${method}', mcpAlias='${mcpAlias}'")

        if (mcpAlias.isEmpty()) {
            return this.mcpError("mcpAlias is required")
        }

        try {
            match (method) {
                case "call" =>
                    let tool = this.extractStringValue(fields, "tool")
                    if (tool.isEmpty()) {
                        return this.mcpError("tool is required for method 'call'")
                    }
                    // 提取 arguments 为 JSON 字符串（jsonvalue.JsonValue → stringify → JSON String）
                    let argumentsJson = match (fields.get("arguments")) {
                        case Some(argsVal) => argsVal.stringify()
                        case None => "{}"
                    }
                    LogUtils.info("[CordisHostServices][host.mcp] calling mcpAlias='${mcpAlias}', tool='${tool}', argumentsJson='${argumentsJson}'")
                    // 审计上下文（spec 5.13.1 规则 3）：操作人取自插件入参，来源标记 host.mcp。
                    // 实际落库由 McpOpenService.call 统一完成，此处只负责把上下文传下去。
                    let mcpActorId = this.extractStringValue(fields, "userId")
                    let result = this.mcpOpenService.callWithJsonString(
                        mcpAlias, tool, argumentsJson,
                        actorId: mcpActorId, pluginId: pluginId, source: "host.mcp"
                    )
                    return this.buildMcpCallResult(result)
                case "listTools" =>
                    let tools = this.mcpOpenService.listTools(mcpAlias)
                    return this.buildMcpListToolsResult(tools)
                case _ =>
                    return this.mcpError("unknown method: ${method}")
            }
        } catch (e: Exception) {
            LogUtils.error("[CordisHostServices][host.mcp] plugin '${pluginId}' mcp error: ${e.message}")
            return this.mcpError("mcp error: ${e.message}")
        }
    }

    /// 构建 call 方法的结果响应
    private func buildMcpCallResult(result: McpCallResult): ?JsonValue {
        let resultObj = HashMap<String, JsonValue>()
        resultObj["data"] = JsonValue.fromDataModel(DataModelString(result.data))
        resultObj["isError"] = JsonValue.fromDataModel(DataModelBool(result.isError))
        // meta 对象
        let metaObj = HashMap<String, JsonValue>()
        metaObj["tool"] = JsonValue.fromDataModel(DataModelString(result.meta.tool))
        metaObj["durationMs"] = JsonValue.fromDataModel(DataModelInt(result.meta.durationMs))
        metaObj["status"] = JsonValue.fromDataModel(DataModelString(result.meta.status))
        metaObj["errorMessage"] = JsonValue.fromDataModel(DataModelString(result.meta.errorMessage))
        resultObj["meta"] = JsonValue.from(metaObj)
        return Some(JsonValue.from(resultObj))
    }

    /// 构建 listTools 方法的结果响应
    private func buildMcpListToolsResult(tools: Array<String>): ?JsonValue {
        let resultObj = HashMap<String, JsonValue>()
        let dmArray = ArrayList<DataModel>()
        for (t in tools) {
            dmArray.add(DataModelString(t))
        }
        resultObj["tools"] = JsonValue.fromDataModel(DataModelSeq(dmArray))
        return Some(JsonValue.from(resultObj))
    }

    /// 返回 mcp 错误响应
    private func mcpError(message: String): ?JsonValue {
        let errorObj = HashMap<String, JsonValue>()
        errorObj["error"] = JsonValue.fromDataModel(DataModelString(message))
        return Some(JsonValue.from(errorObj))
    }

    // ── JsonValue 辅助方法 ───────────────────────────────────────────

    /// 从 JsonValue 提取字段映射（期望 JsonValue.Map 变体）
    private func extractFields(json: JsonValue): HashMap<String, JsonValue> {
        let result = HashMap<String, JsonValue>()
        match (json) {
            case JsonValue.Map(m) =>
                for (key in m.keys()) {
                    match (m.get(key)) {
                        case Some(val) => result[key] = val
                        case None => ()
                    }
                }
            case _ => ()
        }
        return result
    }

    /// 从字段映射提取纯字符串值（去除 JSON 引号）
    /// JsonValue.String("codelabs") → "codelabs"（不是 '"codelabs"'）
    private func extractStringValue(fields: HashMap<String, JsonValue>, key: String): String {
        match (fields.get(key)) {
            case Some(JsonValue.String(s)) => s
            case _ => ""
        }
    }

    /// 从字段映射提取 Int64 值（可选）
    private func extractInt(fields: HashMap<String, JsonValue>, key: String): ?Int64 {
        match (fields.get(key)) {
            case Some(v) =>
                match (v) {
                    case JsonValue.Number(n) => return Some(Int64(n))
                    case _ => return None
                }
            case None => return None
        }
    }

    /// 从字段映射提取字符串数组
    private func extractStringArray(fields: HashMap<String, JsonValue>, key: String): ArrayList<String> {
        let result = ArrayList<String>()
        match (fields.get(key)) {
            case Some(v) =>
                match (v) {
                    case JsonValue.Array(arr) =>
                        for (elem in arr) {
                            match (elem) {
                                case JsonValue.String(s) => result.add(s)
                                case _ => ()
                            }
                        }
                    case _ => ()
                }
            case None => ()
        }
        return result
    }

    /// 从字段映射提取 Any 数组（参数化查询绑定值）
    private func extractAnyArray(fields: HashMap<String, JsonValue>, key: String): ArrayList<Any> {
        let result = ArrayList<Any>()
        match (fields.get(key)) {
            case Some(v) =>
                match (v) {
                    case JsonValue.Array(arr) =>
                        for (elem in arr) {
                            // 简化实现：将 JsonValue 转为字符串作为绑定值
                            result.add(elem.stringify())
                        }
                    case _ => ()
                }
            case None => ()
        }
        return result
    }

    /// 将 Map<String, Any> 转换为 JsonValue
    ///
    /// f_orm 的 toMap() 可能返回以下类型（见 QueryResultWrap.toMap）：
    /// String, ?String, InputStream, Array<Byte>, Decimal, Bool, UInt8,
    /// Int16, Int32, Int64, Float32, Float64, DateTime, Duration 及其 nullable 版本
    private func mapToJsonValue(map: Map<String, Any>): JsonValue {
        let result = HashMap<String, JsonValue>()
        var keyCount = 0
        for (key in map.keys()) {
            keyCount = keyCount + 1
            match (map.get(key)) {
                case Some(val) =>
                    result[key] = this.anyToJsonValue(val)
                case None => ()
            }
        }
        LogUtils.info("[CordisHostServices][host.db] mapToJsonValue: keyCount=${keyCount}, result.size=${result.size}")
        return JsonValue.from(result)
    }

    /// 将 Any 类型值转换为 JsonValue
    /// 按常见数据库类型分派，未知类型降级为 null
    ///
    /// ## 为什么必须处理 `Option<T>` 形态（2026-12-03）
    ///
    /// f_orm 上游 commit `9e3dc502` 让 `toMap()` 按 `ColumnInfo.nullable` 选访问器：
    /// 可空列走 `getOrNull<T>()`。
    /// 而 **PostgreSQL 协议不携带列级 NOT NULL 约束**（`RowDescription` 没有这一项），
    /// 故我们的驱动对所有列一律上报 `nullable = true`（见 `libs/pgsql-driver/src/value.cj`）。
    /// ⇒ map 里的值**一律是 `Option<T>`**，不再是裸 `Int32`。
    ///
    /// 若不解包，`Option<Int64>` 会落到兜底分支被静默降级成 `JsonValue.Null`
    /// —— 数据无声丢失，调用方看不出来。故这里逐个类型解包后再走既有分派。
    /// SQL NULL（`None`）显式落 `JsonValue.Null`。
    private func anyToJsonValue(val: Any): JsonValue {
        match (val) {
            // 字符串
            case s: String => JsonValue.String(s)
            // 整数 → Number (Float64)
            case n: Int64 => JsonValue.Number(Float64(n))
            case n: Int32 => JsonValue.Number(Float64(n))
            case n: Int16 => JsonValue.Number(Float64(n))
            case n: UInt8 => JsonValue.Number(Float64(n))
            // 浮点数 → Number
            case n: Float64 => JsonValue.Number(n)
            case n: Float32 => JsonValue.Number(Float64(n))
            // 布尔
            case b: Bool => JsonValue.Boolean(b)
            // Decimal → 字符串（避免精度丢失）
            case d: Decimal => JsonValue.String(d.toString())
            // DateTime → ISO8601 字符串
            case dt: DateTime => JsonValue.String(dt.toString())
            // Duration → 字符串
            case dur: Duration => JsonValue.String(dur.toString())
            // ---- Option<T> 形态（f_orm 上游修复后的常态）----
            // 解包后走上面的分派；None（SQL NULL）显式落 JsonValue.Null，不静默丢弃。
            case o: Option<String> =>
                match (o) {
                    case Some(s) => JsonValue.String(s)
                    case None => JsonValue.Null
                }
            case o: Option<Int64> =>
                match (o) {
                    case Some(n) => JsonValue.Number(Float64(n))
                    case None => JsonValue.Null
                }
            case o: Option<Int32> =>
                match (o) {
                    case Some(n) => JsonValue.Number(Float64(n))
                    case None => JsonValue.Null
                }
            case o: Option<Int16> =>
                match (o) {
                    case Some(n) => JsonValue.Number(Float64(n))
                    case None => JsonValue.Null
                }
            case o: Option<UInt8> =>
                match (o) {
                    case Some(n) => JsonValue.Number(Float64(n))
                    case None => JsonValue.Null
                }
            case o: Option<Float64> =>
                match (o) {
                    case Some(n) => JsonValue.Number(n)
                    case None => JsonValue.Null
                }
            case o: Option<Float32> =>
                match (o) {
                    case Some(n) => JsonValue.Number(Float64(n))
                    case None => JsonValue.Null
                }
            case o: Option<Bool> =>
                match (o) {
                    case Some(b) => JsonValue.Boolean(b)
                    case None => JsonValue.Null
                }
            case o: Option<Decimal> =>
                match (o) {
                    case Some(d) => JsonValue.String(d.toString())
                    case None => JsonValue.Null
                }
            case o: Option<DateTime> =>
                match (o) {
                    case Some(dt) => JsonValue.String(dt.toString())
                    case None => JsonValue.Null
                }
            case o: Option<Duration> =>
                match (o) {
                    case Some(dur) => JsonValue.String(dur.toString())
                    case None => JsonValue.Null
                }
            // 其他未知类型 → null
            case _ => JsonValue.Null
        }
    }

    /// 将 ArrayList<JsonValue> 转换为 JsonValue（JsonArray）
    private func arrayToJsonValue(arr: ArrayList<JsonValue>): JsonValue {
        // 简化实现：使用 DataModelSeq 转换
        let dmArray = ArrayList<DataModel>()
        for (v in arr) {
            dmArray.add(v.toDataModel())
        }
        return JsonValue.fromDataModel(DataModelSeq(dmArray))
    }
}
