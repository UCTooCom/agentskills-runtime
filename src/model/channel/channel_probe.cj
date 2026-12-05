/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.model.channel

import magic.app.models.uctoo.{LlmChannelPO, LlmChannelModelPO, LlmChannelHealthPO}
import magic.app.dao.uctoo.{LlmChannelModelDAO, LlmChannelHealthDAO}
import magic.utils.http.HttpUtils
import f_orm.*
import std.collection.{HashMap, ArrayList}
import stdx.encoding.json.{JsonValue, JsonObject, JsonArray, JsonString, JsonBool, JsonInt}
import magic.jsonable.JsonUtils
import std.time.DateTime
import magic.log.LogUtils

/**
 * ChannelProbe — 模型清单同步（T016）+ 三枪能力探测（T017）+ 周期健康探活（T026）。
 *
 * 设计（design.md §8 / spec REQ-DMC-008 / REQ-DMC-011）：
 * - 复用既有 OpenAI 兼容协议：清单走 `GET {base}/models`，三枪与探活走 `POST {base}/chat/completions`；
 *   不重写协议实现，保持「确定性在代码」的边界。
 * - 三枪 = chat（同步补全）/ stream（SSE）/ tools（带 function 工具），逐个独立判定，
 *   失败项给出**原始错误原文**（如 200 空体、provider_not_selected），而非笼统「不可用」。
 * - 探测结果写回两层：通道级 `capabilities`/`health`（T017 手动）与 `llm_channel_model` 条目级能力位，
 *   以及 `llm_channel_health` 历史（T026 周期探活）。
 * - 写回**不 bump 通道 revision**：避免探测导致 ModelInstanceCache 整体失效、打断进行中会话（V4 drain）；
 *   能力/健康变化经 T011 的 2s 轮询刷新注册表，2s 内对 catalog / 运行注册表可见。
 * - 周期探活默认不自动翻转 `status`（避免瞬时抖动误摘默认通道）；仅当**连续失败**才置 `degraded`，
 *   恢复后自动归位 `enabled`（REQ-DMC-011 错误率阈值 + 冷却半开语义的简化版）。
 */
public class ChannelProbe {
    private static let INSTANCE = ChannelProbe()

    // 探测请求统一 UA：底层 HTTP 走 curl 时默认 UA 带 curl 字样，
    // 部分网关（如 TokLens）会直接 403 拒绝，导致通道被误判为 degraded。
    private static let DEFAULT_PROBE_UA = "AgentSkills-Runtime/1.0"

    public static func shared(): ChannelProbe {
        INSTANCE
    }

    // ==================== T016：拉模型清单 ====================

    /**
     * 拉取通道模型清单并增量写入 llm_channel_model：新增模型默认 `pending`（REQ-DMC-009，避免网关悄悄上线新模型）。
     * 返回 (新增条数, 明细)；失败返回 (0, 错误原文)。
     */
    public func syncModels(code: String): (Int64, String) {
        try {
            let chOpt = ChannelService.shared().getChannelByCode(code)
            if (chOpt.isNone()) {
                return (0, "通道 ${code} 不存在")
            }
            let ch = chOpt.getOrThrow()
            let baseUrl = ChannelRegistry.shared().resolveBaseUrl(code)
            let apiKey = ChannelRegistry.shared().resolveSecret(code)
            if (baseUrl.isEmpty()) {
                return (0, "通道未配置 base_url，无法拉取模型清单")
            }
            let url = if (baseUrl.endsWith("/")) { baseUrl + "models" } else { baseUrl + "/models" }
            let header = authHeader(apiKey)
            let respOpt = HttpUtils.get(url, header, None)
            if (let Some(s) <- respOpt) {
                return parseAndUpsertModels(ch, s)
            }
            return (0, "拉取模型清单失败（网络不可达或鉴权失败）")
        } catch (e: Exception) {
            return (0, e.message)
        }
    }

    private func parseAndUpsertModels(ch: LlmChannelPO, json: String): (Int64, String) {
        try {
            let root = JsonValue.fromStr(json)
            if (!(root is JsonObject)) {
                return (0, "响应不是 JSON 对象")
            }
            let obj = root.asObject()
            let dataOpt = obj.get("data")
            if (let Some(d) <- dataOpt) {
                if (!(d is JsonArray)) {
                    return (0, "响应无 data 数组（可能鉴权失败或返回错误体）")
                }
                let arr = d.asArray()
                var n = 0
                for (item in arr.getItems()) {
                    if (item is JsonObject) {
                        let io = item.asObject()
                        if (let Some(idv) <- io.get("id")) {
                            if (idv is JsonString) {
                                let mid = idv.asString().getValue()
                                if (!mid.isEmpty()) {
                                    if (tryInsertModel(ch, mid)) {
                                        n = n + 1
                                    }
                                }
                            }
                        }
                    }
                }
                return (Int64(n), "ok")
            }
            return (0, "响应无 data 数组（可能鉴权失败或返回错误体）")
        } catch (e: Exception) {
            return (0, e.message)
        }
    }

    private func tryInsertModel(ch: LlmChannelPO, modelId: String): Bool {
        try {
            let daoOpt = ORM.executor() as LlmChannelModelDAO
            if (let Some(dao) <- daoOpt) {
                if (dao.findModelChannelModelByChannelAndModel(ch.id, modelId).isSome()) {
                    return false
                }
                let po = LlmChannelModelPO(
                    "",
                    ch.id,
                    modelId,
                    None<String>,
                    "",
                    0,
                    0,
                    None<String>,
                    "pending",
                    None<DateTime>,
                    0,
                    None<String>,
                    DateTime.now(),
                    DateTime.now(),
                    None<DateTime>
                )
                let id = dao.insertModelChannelModel(po)
                return id != ""
            }
            return false
        } catch (e: Exception) {
            LogUtils.error("ChannelProbe.tryInsertModel(${ch.code}/${modelId}) 失败：${e.message}")
            return false
        }
    }

    // ==================== T017：三枪能力探测 ====================

    /**
     * 对指定模型跑三枪（chat / stream / tools），写回能力位与健康快照。
     * @param modelId 目标模型；空串则用通道 default_model（再退化为 code）。
     * 返回探测明细 JsonObject（含各枪 ok / detail / capabilities / ok 总判）。
     */
    public func probe(code: String, modelId: String): JsonObject {
        let result = JsonObject()
        try {
            let chOpt = ChannelService.shared().getChannelByCode(code)
            if (chOpt.isNone()) {
                result.put("ok", JsonBool(false))
                result.put("detail", JsonString("通道 ${code} 不存在"))
                return result
            }
            let ch = chOpt.getOrThrow()
            let baseUrl = ChannelRegistry.shared().resolveBaseUrl(code)
            let apiKey = ChannelRegistry.shared().resolveSecret(code)
            let mid = if (modelId.isEmpty()) {
                ch.defaultModel.getOrDefault({ => "" })
            } else {
                modelId
            }

            // T023 模式B（protocol = plugin:<name>）：协议私有，宿主不能假设有
            // OpenAI 兼容的 /chat/completions，委派插件自己实现三枪（契约 §3.4）。
            // 插件只报事实，熔断计数/降级仍由本类后续流程统一处理。
            if (PluginAdapterBridge.isPluginProtocol(ch.protocol)) {
                return this.probeViaPlugin(ch, mid)
            }

            // P1 空密钥通道跳过防护：OpenAI 兼容通道若未配置密钥（secret 为空，含 cookie/SSO 等
            // host 侧不持有 Key 的网关），发出必 401 噪音。直接跳过三枪探测并 WARN，消除探活噪音。
            if (apiKey.isEmpty()) {
                result.put("ok", JsonBool(false))
                result.put("detail", JsonString(
                    "通道 ${code} 未配置密钥（secret 为空），跳过探测；请先在通道管理界面为该通道配置 API Key / 凭据"))
                LogUtils.warn("ChannelProbe.probe 跳过 ${code}：secret 为空，未配置密钥无法探活")
                return result
            }

            // P1 缺 model 通道跳过防护：OpenAI 兼容通道若未配置 default_model（且无显式 modelId），
            // 旧逻辑用通道 code 当模型名发出，必然触发 400 "you must provide a model parameter" /
            // "Missing model"。这里直接跳过三枪探测并给出 WARN 提示，消除手动/UI/agent 探活噪音。
            if (mid.isEmpty()) {
                result.put("ok", JsonBool(false))
                result.put("detail", JsonString(
                    "通道 ${code} 未配置模型（default_model 为空），跳过探测；请先在通道管理界面为该通道设置模型"))
                LogUtils.warn("ChannelProbe.probe 跳过 ${code}：default_model 为空，缺模型无法探活")
                return result
            }

            let (chatOk, chatDetail) = gunChat(baseUrl, apiKey, mid)
            let (streamOk, streamDetail) = gunStream(baseUrl, apiKey, mid)
            let (toolsOk, toolsDetail) = gunTools(baseUrl, apiKey, mid)

            var caps = ArrayList<String>()
            if (chatOk) { caps.add("chat") }
            if (streamOk) { caps.add("stream") }
            if (toolsOk) { caps.add("tools") }
            let capStr = joinCaps(caps)

            // 条目级能力位写回
            writeModelCapabilities(ch, mid, capStr, chatOk)
            // 通道级能力位 + 健康快照（不 bump revision）
            var healthMap = HashMap<String, JsonValue>()
            healthMap.add("chat", JsonBool(chatOk))
            healthMap.add("stream", JsonBool(streamOk))
            healthMap.add("tools", JsonBool(toolsOk))
            healthMap.add("chat_detail", JsonString(truncate(chatDetail, 500)))
            healthMap.add("stream_detail", JsonString(truncate(streamDetail, 500)))
            healthMap.add("tools_detail", JsonString(truncate(toolsDetail, 500)))
            healthMap.add("checked_at", JsonString(DateTime.now().toString()))
            let healthJson = JsonObject(healthMap).toJsonString()
            ChannelService.shared().applyProbeResult(code, capStr, healthJson)
            // 健康历史
            writeHealth(ch, mid, chatOk || streamOk, chatDetail)

            result.put("ok", JsonBool(chatOk || streamOk))
            result.put("chat", JsonBool(chatOk))
            result.put("chat_detail", JsonString(truncate(chatDetail, 500)))
            result.put("stream", JsonBool(streamOk))
            result.put("stream_detail", JsonString(truncate(streamDetail, 500)))
            result.put("tools", JsonBool(toolsOk))
            result.put("tools_detail", JsonString(truncate(toolsDetail, 500)))
            result.put("capabilities", JsonString(capStr))
            return result
        } catch (e: Exception) {
            result.put("ok", JsonBool(false))
            result.put("detail", JsonString(e.message))
            return result
        }
    }

    /**
     * 模式 B 三枪探测（T023）：委派 L3 插件实现，宿主只做结果归一化与写回。
     *
     * 与模式 A 的差异只有"谁来发请求"：模式 A 宿主直接打
     * `POST {base}/chat/completions`，模式 B 由插件自己发（协议私有可能根本没有这个端点）。
     * 归一化后写入 llm_channel.capabilities / health / llm_channel_health 的逻辑与模式 A 完全一致，
     * 这样前端 `probe-result.vue` 与健康总览对两种协议无需区分。
     *
     * 插件不可用 / RPC 失败时返回 ok=false + 原始错误，不抛异常（探测失败不是宿主崩溃）。
     */
    private func probeViaPlugin(ch: LlmChannelPO, modelId: String): JsonObject {
        let result = JsonObject()
        let pluginName = PluginAdapterBridge.pluginNameOf(ch.protocol)
        try {
            // 跨包 JSON 类型转换的坑：cordis RPC 用 jsonvalue.JsonValue，
            // 宿主内部用 stdx 的 JsonValue，两者不通。**不要手写转换器**——
            // 统一走「cordis 侧 stringify() → 文本 → 宿主侧 JsonValue.fromStr」，
            // 这是唯一低风险路径（手工逐字段转换必漏字段且难维护）。
            let rawJson = PluginAdapterBridge.shared().probeText(
                pluginName,
                "{\"channel\":${quoteJson(ch.code)},\"model\":${quoteJson(modelId)}}"
            )
            let parsed = JsonValue.fromStr(rawJson)
            let objOpt = JsonUtils.asJsonObject(parsed)
            if (objOpt.isNone()) {
                result.put("ok", JsonBool(false))
                result.put("detail", JsonString("插件 ${pluginName} 返回格式非法（期望 JSON 对象）"))
                result.put("probe_via", JsonString("plugin:${pluginName}"))
                return result
            }
            let obj = objOpt.getOrThrow()
            let chatOk = jsonBool(obj, "chat", false)
            let streamOk = jsonBool(obj, "stream", false)
            let toolsOk = jsonBool(obj, "tools", false)
            let chatDetail = jsonStr(obj, "chat_detail")
            let streamDetail = jsonStr(obj, "stream_detail")
            let toolsDetail = jsonStr(obj, "tools_detail")

            // 能力位：优先用插件上报的 capabilities，缺失则按三枪结果推
            // 注意读的是已校验过的 obj（不是原始 parsed），复用本文件统一的 jsonStr 辅助
            var capStr = jsonStr(obj, "capabilities")
            if (capStr.isEmpty()) {
                var caps = ArrayList<String>()
                if (chatOk) { caps.add("chat") }
                if (streamOk) { caps.add("stream") }
                if (toolsOk) { caps.add("tools") }
                capStr = joinCaps(caps)
            }

            writeModelCapabilities(ch, modelId, capStr, chatOk)
            var healthMap = HashMap<String, JsonValue>()
            healthMap.add("chat", JsonBool(chatOk))
            healthMap.add("stream", JsonBool(streamOk))
            healthMap.add("tools", JsonBool(toolsOk))
            healthMap.add("chat_detail", JsonString(truncate(chatDetail, 500)))
            healthMap.add("stream_detail", JsonString(truncate(streamDetail, 500)))
            healthMap.add("tools_detail", JsonString(truncate(toolsDetail, 500)))
            healthMap.add("probe_via", JsonString("plugin:${pluginName}"))
            healthMap.add("checked_at", JsonString(DateTime.now().toString()))
            ChannelService.shared().applyProbeResult(ch.code, capStr, JsonObject(healthMap).toJsonString())
            writeHealth(ch, modelId, chatOk || streamOk, chatDetail)

            result.put("ok", JsonBool(chatOk || streamOk))
            result.put("chat", JsonBool(chatOk))
            result.put("chat_detail", JsonString(truncate(chatDetail, 500)))
            result.put("stream", JsonBool(streamOk))
            result.put("stream_detail", JsonString(truncate(streamDetail, 500)))
            result.put("tools", JsonBool(toolsOk))
            result.put("tools_detail", JsonString(truncate(toolsDetail, 500)))
            result.put("capabilities", JsonString(capStr))
            result.put("probe_via", JsonString("plugin:${pluginName}"))
            return result
        } catch (e: Exception) {
            result.put("ok", JsonBool(false))
            result.put("detail", JsonString("插件 ${pluginName} 探测失败：${e.message}"))
            result.put("probe_via", JsonString("plugin:${pluginName}"))
            return result
        }
    }

    /**
     * 周期健康探活（低频兜底，dynamic-model-channel T042）。
     *
     * 【只探「配置完整」的通道】配置缺失（密钥为空 / 缺 default_model）的通道
     * 探了也必然失败，纯属浪费：原实现每轮给这类通道各写一次 DB + 打一行 WARN，
     * 21 通道场景下日均 27,360 次写 + 27,360 行日志噪音，零信息量。
     * 它们的健康快照改由「配置变更时」与「runtime 启动时」刷新
     * （见 `ChannelRegistry.probeChangedChannels`），那才是唯一真正会改变配置的时刻 ——
     * 既消掉了噪音，又不会留下「旧 ok=true 绿灯残留」（T039-A 关心的问题）。
     *
     * 熔断判定统一走 `ChannelService.applyOutcome`，与事件驱动的失败回写共用同一套逻辑，
     * 不会出现「探活说 degraded、事件回写说 enabled」互相打架。
     */
    public func probeHealthAll(): Unit {
        this.probeChannels(false)
    }

    /**
     * 用**显式凭证**探活一个通道并写回结果（T042-E-①/② 的执行端）。
     *
     * 【为什么凭证由调用方传入，而不是这里自己去 ChannelRegistry.shared() 取】
     * 调用方是 `ChannelRegistry.load()`，而 `load()` 处在 **ChannelRegistry 自身静态初始化
     * 的可达链**上：
     *
     * ```text
     *   ChannelRegistry.INSTANCE = ChannelRegistry()
     *     └─ init() 里 subscribe 的事件回调 → this.refresh() → load()
     *          └─ probeChangedChannels() → spawn { … } → 本方法
     * ```
     *
     * 若本方法再经 `ChannelRegistry.shared()` 取凭证，这条链就回到了
     * `ChannelRegistry.INSTANCE` 本身 —— 编译器会直接报
     * `global/static variable 'INSTANCE' is used before initialization during initializing 'INSTANCE'`。
     *
     * ⇒ 由注册表自己（实例方法 `this.resolveSecret` / `this.resolveBaseUrl`）把凭证解出来传进来，
     * **断开自引用**，同时后台线程也顺带省掉了每轮的全表 SELECT（凭证直接来自内存快照）。
     *
     * @param code 通道 code
     * @param baseUrl 通道 base_url（空串视为未配置）
     * @param apiKey 明文密钥（空串 = 未配置）
     * @param modelId 默认模型（空串 = 未配置）
     */
    public func probeWithCredentials(code: String, baseUrl: String, apiKey: String, modelId: String): Unit {
        try {
            if (code.isEmpty()) {
                return
            }
            // 取个短别名：下面 `applyOutcome(modelId: Some(mid))` 用的是命名参数，
            // 写成 `modelId: Some(modelId)` 会与形参同名，读起来容易看错。
            let mid = modelId
            // 配置缺失属「没配」而非「provider 挂了」——
            // 不计入熔断计数、不翻转 status（T039-A 口径），只如实写一条失败快照。
            if (apiKey.isEmpty() || mid.isEmpty()) {
                let reason = if (apiKey.isEmpty()) { "secret_unavailable" } else { "model_missing" }
                LogUtils.info("ChannelProbe.probeWithCredentials ${code}：配置缺失（${reason}），写失败健康快照")
                // 不写健康历史表：那不是一次真实探测，历史表只记真实请求的结果。
                ChannelService.shared().applyOutcome(
                    code, false, reason, recordHistory: false, countFailure: false
                )
                return
            }
            let (ok, detail) = gunChat(baseUrl, apiKey, mid)
            ChannelService.shared().applyOutcome(code, ok, detail, modelId: Some(mid))
        } catch (e: Exception) {
            LogUtils.error("ChannelProbe.probeWithCredentials(${code}) 失败：${e.message}")
        }
    }

    /**
     * 探活主体（周期兜底路径）。
     *
     * 【为什么不自己解析凭证】本方法会经 `ChannelRegistry.shared()` 取凭证，
     * 因此**不能**被 `ChannelRegistry.load()` 直接调用（会形成上面注释里说的静态初始化自引用）。
     * 周期兜底由 `main.cj` 的调度器调用，不在注册表的初始化链上，安全。
     *
     * @param includeUnconfigured 是否处理配置缺失（密钥为空 / 缺模型）的通道
     * @param onlyCode 只探这一个通道；空串表示全部
     */
    private func probeChannels(includeUnconfigured: Bool, onlyCode!: String = ""): Unit {
        try {
            let channels = ChannelService.shared().listChannels()
            for (ch in channels) {
                if (ch.status == "disabled") {
                    continue
                }
                let code = ch.code
                if (!onlyCode.isEmpty() && code != onlyCode) {
                    continue
                }
                let apiKey = ChannelRegistry.shared().resolveSecret(code)
                let mid = ch.defaultModel.getOrDefault({ => "" })
                if ((apiKey.isEmpty() || mid.isEmpty()) && !includeUnconfigured) {
                    continue
                }
                let baseUrl = ChannelRegistry.shared().resolveBaseUrl(code)
                this.probeWithCredentials(code, baseUrl, apiKey, mid)
            }
        } catch (e: Exception) {
            LogUtils.error("ChannelProbe.probeHealthAll 失败：${e.message}")
        }
    }

    // ==================== 三枪私有实现 ====================

    private func gunChat(baseUrl: String, apiKey: String, modelId: String): (Bool, String) {
        if (baseUrl.isEmpty()) {
            return (false, "通道未配置 base_url")
        }
        try {
            let url = if (baseUrl.endsWith("/")) { baseUrl + "chat/completions" } else { baseUrl + "/chat/completions" }
            let body = buildChatBody(modelId, false, false)
            let respOpt = HttpUtils.post(url, authHeader(apiKey), body)
            if (let Some(s) <- respOpt) {
                if (s.contains("choices")) {
                    return (true, "ok")
                }
                return (false, truncate(s, 500))
            }
            return (false, "无响应（网络/鉴权/超时）")
        } catch (e: Exception) {
            return (false, e.message)
        }
    }

    private func gunStream(baseUrl: String, apiKey: String, modelId: String): (Bool, String) {
        if (baseUrl.isEmpty()) {
            return (false, "通道未配置 base_url")
        }
        try {
            let url = if (baseUrl.endsWith("/")) { baseUrl + "chat/completions" } else { baseUrl + "/chat/completions" }
            let body = buildChatBody(modelId, true, false)
            // HttpUtils.post 对 SSE 返回完整响应体字符串；判定含 "data:" 即视为流式可用
            let respOpt = HttpUtils.post(url, authHeader(apiKey), body)
            if (let Some(s) <- respOpt) {
                if (s.contains("data:")) {
                    return (true, "ok")
                }
                return (false, truncate(s, 500))
            }
            return (false, "无响应（网络/鉴权/超时）")
        } catch (e: Exception) {
            return (false, e.message)
        }
    }

    private func gunTools(baseUrl: String, apiKey: String, modelId: String): (Bool, String) {
        if (baseUrl.isEmpty()) {
            return (false, "通道未配置 base_url")
        }
        try {
            let url = if (baseUrl.endsWith("/")) { baseUrl + "chat/completions" } else { baseUrl + "/chat/completions" }
            let body = buildChatBody(modelId, false, true)
            let respOpt = HttpUtils.post(url, authHeader(apiKey), body)
            if (let Some(s) <- respOpt) {
                // 带 tools 请求，2xx 且未被当作错误体返回即视为支持（tool_calls 可选）
                if (s.contains("choices") || s.contains("tool_calls")) {
                    return (true, "ok")
                }
                return (false, truncate(s, 500))
            }
            return (false, "无响应（网络/鉴权/超时）")
        } catch (e: Exception) {
            return (false, e.message)
        }
    }

    // ==================== 写回辅助 ====================

    private func writeModelCapabilities(ch: LlmChannelPO, modelId: String, capStr: String, ok: Bool): Unit {
        try {
            let daoOpt = ORM.executor() as LlmChannelModelDAO
            if (let Some(dao) <- daoOpt) {
                let existing = dao.findModelChannelModelByChannelAndModel(ch.id, modelId)
                if (let Some(po) <- existing) {
                    po.capabilities = capStr
                    if (ok && po.status == "pending") {
                        po.status = "enabled"
                    }
                    po.probedAt = Some(DateTime.now())
                    po.revision = po.revision + 1
                    dao.updateModelChannelModelCapabilities(po)
                }
            }
        } catch (e: Exception) {
            LogUtils.error("ChannelProbe.writeModelCapabilities(${ch.code}/${modelId}) 失败：${e.message}")
        }
    }

    private func writeHealth(ch: LlmChannelPO, modelId: String, ok: Bool, detail: String): Unit {
        try {
            let daoOpt = ORM.executor() as LlmChannelHealthDAO
            if (let Some(dao) <- daoOpt) {
                let po = LlmChannelHealthPO(
                    "",
                    ch.id,
                    Some(modelId),
                    ok,
                    0,
                    None<String>,
                    Some(truncate(detail, 500)),
                    DateTime.now()
                )
                dao.insertModelChannelHealth(po)
            }
        } catch (e: Exception) {
            LogUtils.error("ChannelProbe.writeHealth(${ch.code}/${modelId}) 失败：${e.message}")
        }
    }

    // ==================== HTTP 辅助 ====================

    private func authHeader(apiKey: String): HashMap<String, String> {
        let h = HashMap<String, String>()
        h.add("Content-Type", "application/json")
        // 必须显式声明 UA：底层 HTTP 走 curl 时默认 UA 带 curl 字样，
        // 部分网关（如 TokLens）会直接 403 拒绝，导致探测被误判为通道不可用（degraded）。
        h.add("User-Agent", DEFAULT_PROBE_UA)
        if (!apiKey.isEmpty()) {
            h.add("Authorization", "Bearer ${apiKey}")
        }
        return h
    }

    private func buildChatBody(modelId: String, stream: Bool, tools: Bool): JsonObject {
        let body = JsonObject()
        body.put("model", JsonString(modelId))
        let msgArr = JsonArray()
        let um = JsonObject()
        um.put("role", JsonString("user"))
        um.put("content", JsonString("ping"))
        msgArr.add(um)
        body.put("messages", msgArr)
        body.put("stream", JsonBool(stream))
        body.put("max_tokens", JsonInt(Int64(16)))
        if (tools) {
            let toolsArr = JsonArray()
            let tool = JsonObject()
            tool.put("type", JsonString("function"))
            let fn = JsonObject()
            fn.put("name", JsonString("get_weather"))
            fn.put("description", JsonString("获取指定城市天气"))
            let params = JsonObject()
            params.put("type", JsonString("object"))
            let props = JsonObject()
            let city = JsonObject()
            city.put("type", JsonString("string"))
            city.put("description", JsonString("城市名"))
            props.put("city", city)
            params.put("properties", props)
            let reqArr = JsonArray()
            reqArr.add(JsonString("city"))
            params.put("required", reqArr)
            fn.put("parameters", params)
            tool.put("function", fn)
            toolsArr.add(tool)
            body.put("tools", toolsArr)
        }
        return body
    }

    private func joinCaps(arr: ArrayList<String>): String {
        var s = "["
        var i = 0
        for (x in arr) {
            if (i > 0) {
                s = s + ","
            }
            s = s + "\"" + x + "\""
            i = i + 1
        }
        s = s + "]"
        return s
    }

    // ========== 模式 B 探测结果读取辅助（T023） ==========

    /** 从插件返回的 JSON 对象里读布尔字段，缺失/类型不符时用默认值 */
    private func jsonBool(obj: JsonObject, key: String, defaultVal: Bool): Bool {
        match (obj.get(key)) {
            case Some(v) => JsonUtils.toBool(v).getOrDefault({ => defaultVal })
            case None => defaultVal
        }
    }

    /** 从插件返回的 JSON 对象里读字符串字段，缺失/类型不符时返回空串 */
    private func jsonStr(obj: JsonObject, key: String): String {
        match (obj.get(key)) {
            case Some(v) => JsonUtils.toString(v).getOrDefault({ => "" })
            case None => ""
        }
    }

    /**
     * 把字符串包成 JSON 字符串字面量（含转义），用于拼 params 文本。
     * 通道 code / 模型 id 都是配置值，可能含引号或反斜杠，必须转义。
     */
    private func quoteJson(s: String): String {
        let obj = JsonObject()
        obj.put("v", JsonString(s))
        // 产出 {"v":"..."}，再截出 "..." 部分
        let text = obj.toJsonString()
        let marker = "\"v\":"
        if (let Some(idx) <- text.indexOf(marker)) {
            let start = idx + marker.size
            return text[start..(text.size - 1)]
        }
        return "\"\""
    }

    private func truncate(s: String, n: Int64): String {
        if (s.size <= n) {
            return s
        }
        let runes = s.toRuneArray()
        if (runes.size <= n) {
            return s
        }
        var out = ""
        var i = Int64(0)
        while (i < n) {
            out = out + runes[i].toString()
            i = i + 1
        }
        return out + "..."
    }
}
