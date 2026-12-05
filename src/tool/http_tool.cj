/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.tool

import magic.core.tool.{ToolException, ToolResponse, ToolParameter}
import magic.core.AgentSessionContext
import magic.utils.http.HttpUtils
import magic.jsonable.TypeSchema
import magic.log.LogUtils
import std.collection.HashMap
import stdx.encoding.json.{JsonValue, JsonObject, JsonString}
import std.convert.*

/**
 * Built-in HTTP client tool for making HTTP requests
 * This tool is available to all skills and agents
 */
public class HttpTool <: AbsTool {
    /// per-agent 会话上下文（v1.4）：由 SkillAwareAgent 注册工具时注入，
    /// 与 LRT 工具的上下文注入范式一致。全局单例不得作为 token 键来源。
    private let _sessionContext: ?AgentSessionContext

    public static let NAME = "http_request"
    
    public static let DESC = """
    A built-in HTTP client tool for making HTTP requests.
    Supports GET, POST, PUT, DELETE, PATCH methods with JSON body.
    Use this tool to send HTTP requests to external APIs.
    """

    /// `sessionContext` 为命名可选参数：老调用方 `HttpTool()` 保持可用；
    /// WebMCP 链路传 `Some(agentSessionContext)`，使每个 agent 实例持有自己的 token 键来源。
    public init(sessionContext!: ?AgentSessionContext = None) {
        super()
        this._sessionContext = sessionContext
        _extra = HashMap([
            ("filterable", "true"),
            ("terminal", "false"),
            ("compactable", "true")
        ])
    }

    public prop name: String {
        get() { HttpTool.NAME }
    }

    public prop description: String {
        get() { HttpTool.DESC }
    }

    public prop parameters: Array<ToolParameter> {
        get() {
            [
                ToolParameter("method", "HTTP method (GET, POST, PUT, DELETE, PATCH)", TypeSchema.Str),
                ToolParameter("url", "The full URL to request", TypeSchema.Str),
                ToolParameter("headers", "Optional JSON object of request headers", TypeSchema.Str),
                ToolParameter("body", "Optional JSON object of request body", TypeSchema.Str),
                ToolParameter("timeout", "Optional timeout in milliseconds (default 30000)", TypeSchema.Int)
            ]
        }
    }

    public prop retType: TypeSchema {
        get() { TypeSchema.Str }
    }

    public prop examples: Array<String> {
        get() {
            [
                """
                {
                  "method": "GET",
                  "url": "https://api.example.com/data"
                }
                """,
                """
                {
                  "method": "POST",
                  "url": "https://api.example.com/login",
                  "headers": "{\"Content-Type\": \"application/json\"}",
                  "body": "{\"username\": \"demo\", \"password\": \"123456\"}"
                }
                """
            ]
        }
    }

    override public func invoke(args: HashMap<String, JsonValue>): ToolResponse {
        try {
            LogUtils.info("[HttpTool] Executing HTTP request with ${args.size} arguments")
            
            var method = ""
            var url = ""
            if (let Some(methodValue) <- args.get("method")) {
                let strValue = methodValue.toString()
                method = if (strValue.startsWith("\"") && strValue.endsWith("\"")) {
                    strValue[1..(strValue.size - 1)]
                } else {
                    strValue
                }
            } else {
                throw ToolException("Parameter 'method' is required")
            }
            
            if (let Some(urlValue) <- args.get("url")) {
                let strValue = urlValue.toString()
                url = if (strValue.startsWith("\"") && strValue.endsWith("\"")) {
                    strValue[1..(strValue.size - 1)]
                } else {
                    strValue
                }
            } else {
                throw ToolException("Parameter 'url' is required")
            }
            
            let headers = HashMap<String, String>()
            if (let Some(headersValue) <- args.get("headers")) {
                var cleanHeadersValue = ""
                match (headersValue) {
                    case jStr: JsonString =>
                        cleanHeadersValue = jStr.getValue()
                    case _ =>
                        let strValue = headersValue.toString()
                        cleanHeadersValue = if (strValue.startsWith("\"") && strValue.endsWith("\"")) {
                            strValue[1..(strValue.size - 1)]
                        } else {
                            strValue
                        }
                }
                if (!cleanHeadersValue.isEmpty()) {
                    try {
                        let jsonHeaders = JsonValue.fromStr(cleanHeadersValue).asObject()
                        for ((key, value) in jsonHeaders.getFields()) {
                            let headerValue = match (value) {
                                case vStr: JsonString => vStr.getValue()
                                case _ => value.toString()
                            }
                            headers.add(key, headerValue)
                        }
                    } catch (ex: Exception) {
                        LogUtils.info("[HttpTool] Failed to parse headers: ${ex.message}")
                    }
                }
            }
            
            var hasContentType = false
            var hasAuthorization = false
            for ((k, v) in headers) {
                if (k == "Content-Type") {
                    hasContentType = true
                }
                if (k == "Authorization") {
                    hasAuthorization = true
                }
            }
            if (!hasContentType) {
                headers.add("Content-Type", "application/json")
            }
            
            let tokenManager = TokenManager.getInstance()
            // v1.4：token 键由 per-agent 上下文派生，不读 WebMCPToolContext 的全局默认绑定。
            // 每个 agent 实例持有自己的 _sessionContext，A/B 并发不会互相覆盖。
            var tokenKey = ""
            if (let Some(ctx) <- this._sessionContext) {
                if (!ctx.userId.isEmpty()) {
                    tokenKey = "u:" + ctx.userId
                }
            }
            
            if (!hasAuthorization && !tokenManager.isLoginEndpoint(url)) {
                var tokenOpt: Option<String> = None
                if (!tokenKey.isEmpty()) {
                    tokenOpt = tokenManager.getAccessToken(tokenKey)
                }
                match (tokenOpt) {
                    case Some(token) =>
                        headers.add("Authorization", "Bearer ${token}")
                        LogUtils.info("[HttpTool] Auto-injected Authorization header from delegated token, tokenKey=${tokenKey}")
                    case None =>
                        if (tokenKey.isEmpty()) {
                            LogUtils.info("[HttpTool] No agent session context, skip Authorization auto-inject")
                        } else {
                            LogUtils.info("[HttpTool] No delegated token for tokenKey=${tokenKey}, skip Authorization auto-inject")
                        }
                }
            }
            
            var bodyOpt: Option<JsonObject> = None
            if (let Some(bodyValue) <- args.get("body")) {
                var cleanValue = ""
                match (bodyValue) {
                    case jStr: JsonString =>
                        cleanValue = jStr.getValue()
                    case _ =>
                        let strValue = bodyValue.toString()
                        cleanValue = if (strValue.startsWith("\"") && strValue.endsWith("\"")) {
                            strValue[1..(strValue.size - 1)]
                        } else {
                            strValue
                        }
                }
                LogUtils.info("[HttpTool] Body clean value: ${cleanValue}")
                if (!cleanValue.isEmpty()) {
                    try {
                        let jsonBody = JsonValue.fromStr(cleanValue).asObject()
                        LogUtils.info("[HttpTool] Parsed body: ${jsonBody.toJsonString()}")
                        bodyOpt = Some(jsonBody)
                    } catch (ex: Exception) {
                        LogUtils.error("[HttpTool] Failed to parse body: ${ex.message}")
                    }
                }
            } else {
                LogUtils.info("[HttpTool] No body parameter provided")
            }
            
            LogUtils.info("[HttpTool] Sending ${method} request to ${url}")
            LogUtils.info("[HttpTool] Headers: ${headers.toString()}")
            
            var resultOpt: Option<String> = None
            if (method.toAsciiUpper() == "GET") {
                resultOpt = HttpUtils.get(url, headers, bodyOpt, verify: false)
            } else if (method.toAsciiUpper() == "POST") {
                if (let Some(b) <- bodyOpt) {
                    resultOpt = HttpUtils.post(url, headers, b, verify: false)
                } else {
                    resultOpt = HttpUtils.get(url, headers, None, verify: false)
                }
            } else {
                LogUtils.error("[HttpTool] Unsupported HTTP method: ${method}")
            }
            
            if (let Some(result) <- resultOpt) {
                LogUtils.info("[HttpTool] Received response: ${if (result.size > 200) { result[0..200] + "..." } else { result }}")
                
                try {
                    let jsonResponse = JsonValue.fromStr(result)
                    
                    if (tokenManager.isLoginEndpoint(url)) {
                        match (jsonResponse) {
                            case respObj: JsonObject =>
                                let tokenInfoOpt = tokenManager.parseLoginResponse(respObj)
                                match (tokenInfoOpt) {
                                    case Some(tokenInfo) =>
                                        if (tokenKey.isEmpty()) {
                                            LogUtils.warn("[HttpTool] No agent session context, cannot save delegated token")
                                        } else {
                                            tokenManager.setToken(tokenKey, tokenInfo)
                                            LogUtils.info("[HttpTool] Auto-saved delegated token, tokenKey=${tokenKey}")
                                        }
                                    case None => ()
                                }
                            case _ => ()
                        }
                    }
                    
                    let wrapper = JsonObject()
                    wrapper.put("success", JsonString("true"))
                    wrapper.put("status", JsonString("200"))
                    wrapper.put("method", JsonString(method))
                    wrapper.put("url", JsonString(url))
                    wrapper.put("response", jsonResponse)
                    return ToolResponse(wrapper.toJsonString())
                } catch (ex: Exception) {
                    let wrapper = JsonObject()
                    wrapper.put("success", JsonString("true"))
                    wrapper.put("status", JsonString("200"))
                    wrapper.put("method", JsonString(method))
                    wrapper.put("url", JsonString(url))
                    wrapper.put("response", JsonString(result))
                    return ToolResponse(wrapper.toJsonString())
                }
            } else {
                let errorJson = JsonObject()
                errorJson.put("success", JsonString("false"))
                errorJson.put("error", JsonString("Request failed - no response received"))
                errorJson.put("method", JsonString(method))
                errorJson.put("url", JsonString(url))
                return ToolResponse(errorJson.toJsonString())
            }
        } catch (ex: Exception) {
            LogUtils.error("[HttpTool] Error executing HTTP request: ${ex.message}")
            let errorJson = JsonObject()
            errorJson.put("success", JsonString("false"))
            errorJson.put("error", JsonString(ex.message))
            // 针对底层 chunked 解析失败，给出可操作的替代建议
            if (ex.message.contains("chunk terminator") || ex.message.contains("chunked")) {
                errorJson.put("suggestion", JsonString("该数据源的 HTTP chunked 响应格式不兼容，请改用技能目录下的 scripts/*.py 脚本（通过 python_execute 工具）获取数据。"))
            }
            return ToolResponse(errorJson.toJsonString())
        }
    }
}
