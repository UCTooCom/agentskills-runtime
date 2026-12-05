package magic.app.core.middleware

import magic.app.core.http.{HttpRequest, HttpResponse, HttpMethod}
import magic.app.services.uctoo.OperateLogService
import magic.app.services.uctoo.SensitiveKeyRule
import std.collection.{HashMap, ArrayList}
import std.unicode.*
import std.convert.Parsable
import stdx.encoding.json.{JsonValue, JsonObject, JsonString, JsonArray}

/**
 * 操作日志中间件
 * 自动记录所有API请求的操作日志
 *
 * operate 列根据路由路径推断更有意义的操作类型：
 * - 认证类路由：signin->login, signup->register, logout->logout
 * - CRUD 路由：根据路径最后一段推断：add->create, edit->update, del->delete
 * - 分页查询：limit/page -> list
 * - 单条查询：id -> read
 * - 其他情况使用 HTTP 方法
 */
public class OperateLogMiddleware <: Middleware {

    public func handle(req: HttpRequest, res: HttpResponse, next: () -> Unit): Unit {
        let method = getMethodString(req.method)
        let path = req.uri.path
        let ip = getClientIp(req)
        let params = getRequestParams(req)

        let userId = req.getLocals("userId")
        var creator: ?String = None<String>
        if (let Some(u) <- userId) {
            let sOpt = u as String
            if (let Some(s) <- sOpt) {
                creator = Some(s)
            }
        }

        // P2-T21 归因四元组：从 locals 读委托身份（P1 DeserializeUserMiddleware 写入）。
        // getLocals 返回 ?Any，需 as String 二次解包；老 token 缺 claim 为 "" → 归一为空串。
        let agentInstanceId = localString(req, "agentInstanceId")
        let delegationId = localString(req, "delegationId")
        let actorType = localString(req, "actorType")

        next()

        let operate = inferOperateFromPath(req.method, path)
        OperateLogService.recordApiLog(
            operate, path, params, ip, method, creator,
            agentInstanceId: agentInstanceId,
            delegationId: delegationId,
            actorTypeValue: actorType
        )
    }

    /// 从 req.locals 安全取字符串：?Any → as String → 空串归一
    private func localString(req: HttpRequest, key: String): String {
        if (let Some(v) <- req.getLocals(key)) {
            let sOpt = v as String
            if (let Some(s) <- sOpt) {
                return s
            }
        }
        return ""
    }
    
    private func getClientIp(req: HttpRequest): String {
        let xForwardedFor = req.header("X-Forwarded-For")
        if (let Some(ipStr) <- xForwardedFor) {
            let parts = ipStr.split(",")
            if (parts.size > 0) {
                return parts[0].trimAscii()
            }
            return ipStr
        }
        
        let xRealIp = req.header("X-Real-IP")
        if (let Some(ipStr) <- xRealIp) {
            return ipStr
        }
        
        return "unknown"
    }
    
    /**
     * 拼装请求参数串（落进 `operate_log.params`）。
     *
     * ## 脱敏口径（N8 / T-011 B 块）
     *
     * 改造前本方法**无条件**把 `req.body` 原文以 `_body` 写进参数串，
     * 而中间件是全局挂载的（`main.cj` 的 `setupMiddlewares`），
     * 覆盖全部 `/uctoo/config/` 下的写接口 ——
     * 于是「往配置里写一把密钥」这个动作，会把密钥明文复制进审计表。
     *
     * 现在的口径：
     *
     * 1. **配置写入路由**（`/uctoo/config/` 下的 `add|edit|del|key|batch|import`）：
     *    降级为**无 body 的路由级记录**（`_body` 记 `{}`）。
     *    配置写入的权威审计是 `sync_log`（可按 `source_path = env_key` 检索到
     *    操作人与结果），`operate_log` 不再落 body 原文。
     * 2. **其余路由**：按 `SensitiveKeyRule` 对 JSON / 表单里的**敏感键名**掩码。
     *    判定规则**复用单点**（`SensitiveKeyRule`），不新增第二判定点（MNT-2）。
     * 3. **没有命中敏感键时保持原样**：不做无谓的重新序列化，
     *    非敏感路由的审计内容与改造前逐字节一致。
     */
    private func getRequestParams(req: HttpRequest): String {
        let params = HashMap<String, String>()
        let path = req.uri.path

        let keys = req.queryParams.keys()
        for (key in keys) {
            if (let Some(v) <- req.queryParams.get(key)) {
                // query 里同样可能带密钥（如 `?api_key=xxx`），按敏感键名掩码
                params.add(key, OperateLogMiddleware.maskIfSensitiveKey(key, v))
            }
        }

        if (req.body.size > 0) {
            params.add("_body", OperateLogMiddleware.maskBody(req.body, path))
        }

        var result = "{"
        var first = true
        for (key in params.keys()) {
            if (!first) {
                result = result + ","
            }
            first = false
            if (let Some(v) <- params.get(key)) {
                result = result + "\"${key}\":\"${v}\""
            }
        }
        result = result + "}"
        return result
    }

    /**
     * 敏感键掩码 —— 复用 `SensitiveKeyRule` 单点规则。
     *
     * 参数:
     *   - key: 字段名 / query 参数名
     *   - value: 原始值
     *
     * 返回:
     *   - String: 敏感键返回 `***`；否则原样返回
     */
    private static func maskIfSensitiveKey(key: String, value: String): String {
        if (SensitiveKeyRule.isSensitive(key)) {
            return SensitiveKeyRule.MASK
        }
        value
    }

    /**
     * 请求体脱敏（入口分流）。
     *
     * 参数:
     *   - body: 请求体原文
     *   - path: 请求路径
     *
     * 返回:
     *   - String: 脱敏后的请求体（配置写入路由返回 `{}`）
     */
    private static func maskBody(body: String, path: String): String {
        // ① 配置写入路由：降级为无 body 的路由级记录
        if (OperateLogMiddleware.isConfigWriteRoute(path)) {
            return "{}"
        }
        // ② JSON 体：按敏感键名掩码
        match (OperateLogMiddleware.maskJsonBody(body)) {
            case Some(masked) => return masked
            case None => ()
        }
        // ③ 表单体：按敏感键名掩码
        match (OperateLogMiddleware.maskFormBody(body)) {
            case Some(masked) => return masked
            case None => ()
        }
        // ④ 既不是 JSON 也不是表单：保持原样（与改造前一致）
        body
    }

    /**
     * 判断是否「配置写入路由」。
     *
     * 路由形态见 `ConfigRoute.cj`：
     * - `POST /api/v1/uctoo/config/add`
     * - `POST /api/v1/uctoo/config/edit`
     * - `POST /api/v1/uctoo/config/del`
     * - `POST /api/v1/uctoo/config/batch`
     * - `POST /api/v1/uctoo/config/import`
     * - `POST /api/v1/uctoo/config/key/:key`
     *
     * 参数:
     *   - path: 请求路径
     *
     * 返回:
     *   - Bool: 命中配置写入路由即为 true
     */
    private static func isConfigWriteRoute(path: String): Bool {
        let segments = path.split("/")
        var idx = 0
        var found = false
        while (idx < segments.size) {
            if (segments[idx] == "config" && idx > 0 && segments[idx - 1] == "uctoo") {
                found = true
                break
            }
            idx++
        }
        if (!found || idx + 1 >= segments.size) {
            return false
        }
        let action = segments[idx + 1]
        match (action) {
            case "add" | "edit" | "del" | "batch" | "import" | "key" => true
            case _ => false
        }
    }

    /**
     * JSON 请求体脱敏。
     *
     * **只在真的命中敏感键时返回新串**（`Some`）；没命中返回 `None`，
     * 让调用方保留原始 body —— 非敏感路由的审计内容与改造前逐字节一致。
     *
     * 参数:
     *   - body: 请求体原文
     *
     * 返回:
     *   - Option<String>: 掩码后的 JSON 串；未命中敏感键为 `None`
     */
    private static func maskJsonBody(body: String): Option<String> {
        try {
            let parsed = JsonValue.fromStr(body)
            let (masked, changed) = OperateLogMiddleware.maskJsonValue(parsed)
            if (!changed) {
                return None<String>
            }
            Some(masked.toJsonString())
        } catch (e: Exception) {
            // 不是合法 JSON（表单 / multipart / 纯文本）→ 交给表单分支
            None<String>
        }
    }

    /**
     * 递归掩码 JSON 值。
     *
     * 返回:
     *   - (JsonValue, Bool): 掩码后的值 + 是否真的发生过掩码
     */
    private static func maskJsonValue(value: JsonValue): (JsonValue, Bool) {
        if (value is JsonObject) {
            let obj = value.asObject()
            let maskedObj = JsonObject()
            var changed = false
            for ((k, v) in obj.getFields()) {
                if (SensitiveKeyRule.isSensitive(k)) {
                    maskedObj.put(k, JsonString(SensitiveKeyRule.MASK))
                    changed = true
                } else {
                    let (maskedChild, childChanged) = OperateLogMiddleware.maskJsonValue(v)
                    maskedObj.put(k, maskedChild)
                    if (childChanged) {
                        changed = true
                    }
                }
            }
            let masked: JsonValue = maskedObj
            return (masked, changed)
        }
        if (value is JsonArray) {
            let arr = value.asArray()
            let items = arr.getItems()
            let maskedItems = ArrayList<JsonValue>()
            var changed = false
            for (item in items) {
                let (maskedItem, itemChanged) = OperateLogMiddleware.maskJsonValue(item)
                maskedItems.add(maskedItem)
                if (itemChanged) {
                    changed = true
                }
            }
            let masked: JsonValue = JsonArray(maskedItems.toArray())
            return (masked, changed)
        }
        (value, false)
    }

    /**
     * 表单体脱敏（`k1=v1&k2=v2` 形态）。
     *
     * 只在真的命中敏感键时返回新串（`Some`）；没命中返回 `None`。
     *
     * 参数:
     *   - body: 请求体原文
     *
     * 返回:
     *   - Option<String>: 掩码后的表单串；未命中敏感键为 `None`
     */
    private static func maskFormBody(body: String): Option<String> {
        if (!body.contains("=")) {
            return None<String>
        }
        let pairs = body.split("&")
        var masked = ""
        var changed = false
        var first = true
        for (pair in pairs) {
            if (pair.isEmpty()) {
                continue
            }
            if (!first) {
                masked = masked + "&"
            }
            first = false
            match (pair.indexOf('=')) {
                case Some(pos) =>
                    let key = pair[0..pos]
                    if (SensitiveKeyRule.isSensitive(key)) {
                        masked = masked + key + "=" + SensitiveKeyRule.MASK
                        changed = true
                    } else {
                        masked = masked + pair
                    }
                case None =>
                    masked = masked + pair
            }
        }
        if (changed) {
            return Some(masked)
        }
        None<String>
    }
    
    private func getMethodString(method: HttpMethod): String {
        match (method) {
            case HttpMethod.GET => "GET"
            case HttpMethod.POST => "POST"
            case HttpMethod.PUT => "PUT"
            case HttpMethod.DELETE => "DELETE"
            case HttpMethod.PATCH => "PATCH"
            case HttpMethod.HEAD => "HEAD"
            case HttpMethod.OPTIONS => "OPTIONS"
        }
    }
    
    private func inferOperateFromPath(method: HttpMethod, path: String): String {
        let lastSegment = getLastPathSegment(path)
        match (method) {
            case HttpMethod.POST => inferPostOperate(lastSegment, path)
            case HttpMethod.GET => inferGetOperate(lastSegment, path)
            case HttpMethod.PUT => "update"
            case HttpMethod.DELETE => "delete"
            case _ => getMethodString(method).toLower()
        }
    }

    private func getLastPathSegment(path: String): String {
        let parts = path.split("/")
        if (parts.size > 0) {
            return parts[parts.size - 1]
        }
        return ""
    }

    private func inferPostOperate(lastSegment: String, path: String): String {
        match (lastSegment) {
            case "signin" => "login"
            case "signup" => "register"
            case "logout" => "logout"
            case "resetpassword" => "resetPassword"
            case "add" => "create"
            case "edit" => "update"
            case "del" => "delete"
            case "empty-recycle-bin" => "emptyRecycleBin"
            case "export" => "export"
            case "load-db-info" => "loadDbInfo"
            case "get-db-table-list" => "getDbTableList"
            case "generateCrud" => "generateCrud"
            case "generate-all-crud" => "generateAllCrud"
            case "authorize" => "authorize"
            case "revoke" => "revoke"
            case "getUserMenuTree" => "getUserMenuTree"
            case "getAllMenuTree" => "getAllMenuTree"
            case "getLangById" => "getLangById"
            case "format" => "format"
            case _ => if (path.contains("/uctoo/")) {
                lastSegment
            } else {
                getActionFromPath(path)
            }
        }
    }

    private func inferGetOperate(lastSegment: String, path: String): String {
        if (lastSegment == "list" || lastSegment == "all") {
            return "list"
        }
        if (isNumericString(lastSegment)) {
            return "read"
        }
        if (lastSegment.contains(":")) {
            return "read"
        }
        match (lastSegment) {
            case "export" => "export"
            case "me" => "getCurrentUser"
            case "checktoken" => "checkToken"
            case "info" => "info"
            case "list" => "list"
            case _ => if (path.contains("/uctoo/")) {
                lastSegment
            } else {
                "read"
            }
        }
    }

    private func isNumericString(s: String): Bool {
        if (s.isEmpty()) {
            return false
        }
        try {
            let _ = Int64.parse(s)
            return true
        } catch (e: Exception) {
            return false
        }
    }

    private func getActionFromPath(path: String): String {
        let segments = path.split("/")
        var i = segments.size - 1
        while (i >= 0) {
            let segment = segments[i]
            if (segment != "api" && segment != "v1" && segment != "uctoo") {
                return segment
            }
            i = i - 1
        }
        return "unknown"
    }
}
