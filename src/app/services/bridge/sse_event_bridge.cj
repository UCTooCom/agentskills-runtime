/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.bridge

import magic.interaction.{EventHandlerManager, ChatModelEndEvent, ChatModelEndEventHandler, ToolCallStartEvent, ToolCallStartEventHandler, ToolCallEndEvent, ToolCallEndEventHandler, EventResponse}
import magic.tool.webmcp.SSEConnectionManager
import magic.core.agent.Agent
import magic.core.tool.ToolRequest
import magic.skill.SkillAwareAgent
import magic.log.LogUtils
import std.collection.HashMap
import std.sync.{AtomicBool, ReentrantMutex}
import std.core.Duration
import std.time.DateTime

import stdx.encoding.json.{JsonObject, JsonString}

/**
 * SSE 事件桥接器
 *
 * v16 实时思维链显示：在 ReAct 执行过程中，每次 LLM 调用完成时（ChatModelEndEvent），
 * 将 reasoning_content 实时推送到前端 SSE 通道，而非等 agent.chat() 返回后才推送。
 *
 * 设计模式：与 WebSocketEventBridge 类似的单例 + 全局事件处理器注册，
 * 但推送目标是 SSEConnectionManager（按 sessionId 推送），而非 WebSocket 广播。
 *
 * 生命周期：
 *   WebMCPProtocol.handleCompletionComplete
 *     ├── SSEEventBridge.instance.init(sseManager, sessionId)  // agent.chat() 之前
 *     ├── agent.chat(agentRequest)                              // ReAct 执行，ChatModelEndEvent 自动触发
 *     └── SSEEventBridge.instance.clear(sessionId)             // agent.chat() 之后
 *
 * v1.5：所有状态按 sessionId 分槽；事件优先从 evt.agent 的会话上下文反查 sessionId，
 * 并发的两路 agent 不再共用同一个可变字段。
 *
 * v1.9 / T-H2：分槽额外登记「在途运行的 requestId」，
 * 同槽并发时拒绝覆盖与重置计数，清理时按 requestId 定向。
 */
public class SSEEventBridge {
    private static var instance_: Option<SSEEventBridge> = None<SSEEventBridge>

    /// v1.5：SSE 连接管理器按 sessionId 分槽保存。
    /// 此前是单个可变字段，后到的并发请求会覆盖前一路，事件被推到错误通道。
    private let _sseManagers = HashMap<String, SSEConnectionManager>()

    /// 兜底会话：仅当事件无法反查 agent 会话时使用（兼容非 SkillAwareAgent 路径）。
    private var _lastSessionId: String = ""

    /// 是否已注册事件处理器（避免重复注册）
    private static var _registered: AtomicBool = AtomicBool(false)

    /// 保护各分槽状态的并发访问
    private let _mutex = ReentrantMutex()

    /// reasoning 步骤计数器（按 sessionId，为每个 reasoning 块生成唯一 id）
    private let _reasoningStepCounts = HashMap<String, Int64>()

    /// 工具调用序号（按 sessionId，生成稳定的 toolCallId）
    private let _toolCallSeqs = HashMap<String, Int64>()

    /// 在途运行登记：sessionId -> 本轮 requestId（T-H2 同槽并发保护）。
    ///
    /// 用途有二：
    ///   1. `initialize` 时检测「同一 sid 已有未完成运行」——不再覆盖连接管理器、
    ///      不再把 reasoning / toolCall 计数归零（归零会让在途那轮的 step id 重新开始，
    ///      前端据此切轮次，表现为两轮的思维链混在一起）；
    ///   2. `clear` 时按 requestId 定向清理——先完成的那一轮不会把后一轮的槽删掉。
    private let _activeRuns = HashMap<String, String>()

    /// 在途运行的开始时刻：sessionId -> 起始毫秒时间戳（T-H2 陈旧占用接管）。
    ///
    /// 与 `_activeRuns` 同步写入 / 删除。用于判定「槽里的在途运行是否已陈旧」：
    /// 若上一轮异常退出（进程被杀 / 连接被掐）没走到 `clear`，
    /// 槽会被永久占用，后续同 sid 的正常请求一律被判并发冲突 → 该 sid 彻底不可用。
    /// 超过 `STALE_RUN_THRESHOLD_MS` 即视为陈旧，允许新请求接管。
    private let _activeRunStarts = HashMap<String, Int64>()

    /// 陈旧占用阈值：30 分钟（毫秒）。
    ///
    /// 取值依据：ReAct 单轮最长可达 15 分钟（见 WebMCPProtocol 的 progress 定时器注释），
    /// 留一倍余量；超过即认为上一轮早已失联。
    public static let STALE_RUN_THRESHOLD_MS: Int64 = 1800000

    /// 在途工具调用：`sessionId|toolName` -> toolCallId（避免跨会话同名工具互相配对）
    private let _openToolCalls = HashMap<String, String>()

    /// 单条工具结果推送给前端时的最大 Rune 数（超出截断，避免 SSE 负载过大拖慢界面）
    private static let TOOL_RESULT_MAX_RUNES: Int64 = 2000

    public static prop instance: SSEEventBridge {
        get() {
            match (instance_) {
                case Some(v) => v
                case None =>
                    let inst = SSEEventBridge()
                    instance_ = Some(inst)
                    inst
            }
        }
    }

    public init() {}

    /**
     * 初始化 SSE 事件桥接，注册全局事件处理器
     * 在 agent.chat() 调用前由 WebMCPProtocol 调用
     *
     * T-H2 同槽并发保护：同一 sessionId 上若已有未完成运行，
     * 本次**不覆盖**已登记的连接管理器、**不重置** reasoning / toolCall 计数，
     * 只打一条 ERROR 日志暴露冲突。计数被归零会让在途那轮的 step id 重新从 0 开始，
     * 前端据此切分 ReAct 轮次，于是两轮的思维链/正文互相串（2026-11-22 事故 D3 的放大器）。
     *
     * T-H2 陈旧占用接管：若槽内已有运行且**已超过 `STALE_RUN_THRESHOLD_MS`**，
     * 判定为上一轮异常退出（进程被杀 / 连接被掐）留下的残留，
     * 此时允许本次接管（清干净旧计数后重新登记），避免该 sid 被永久焊死。
     *
     * @param requestId 本轮请求标识（JSON-RPC id）。用于定向清理与冲突定位；
     *                  传空串表示「不登记归属」（旧调用方兼容路径）。
     */
    public func initialize(sseManager: ?SSEConnectionManager, sessionId: String, requestId!: String = ""): Unit {
        var conflict = false
        var staleTakenOver = false
        // 先取当前时间戳：在 synchronized 闭包外取值，避免闭包捕获 this。
        let now = SSEEventBridge.nowMillis()
        synchronized(_mutex) {
            let owner = _activeRuns.get(sessionId).getOrDefault({ => "" })
            if (!owner.isEmpty()) {
                let startedAt = _activeRunStarts.get(sessionId).getOrDefault({ => 0 })
                let elapsed = now - startedAt
                if (startedAt > 0 && elapsed > SSEEventBridge.STALE_RUN_THRESHOLD_MS) {
                    // 陈旧占用：上一轮早已失联（异常退出 / 连接被掐），允许本次接管。
                    // 接管时把旧计数一并清掉，避免 step id 从半途继续。
                    staleTakenOver = true
                    LogUtils.error("SSEEventBridge", "检测到陈旧占用（已滞留 ${elapsed}ms），本次接管分槽: sessionId=${sessionId}, 原 requestId=${owner}, 新 requestId=${requestId}")
                    _reasoningStepCounts.remove(sessionId)
                    _toolCallSeqs.remove(sessionId)
                    _activeRuns.remove(sessionId)
                    _activeRunStarts.remove(sessionId)
                    if (let Some(mgr) <- sseManager) {
                        _sseManagers.add(sessionId, mgr)
                    }
                    _reasoningStepCounts.add(sessionId, 0)
                    _toolCallSeqs.add(sessionId, 0)
                    _activeRuns.add(sessionId, requestId)
                    _activeRunStarts.add(sessionId, now)
                    _lastSessionId = sessionId
                } else {
                    conflict = true
                    LogUtils.error("SSEEventBridge", "同槽并发冲突：sessionId=${sessionId} 已有在途运行 requestId=${owner}，本次 requestId=${requestId}，拒绝覆盖分槽（不重置计数）")
                }
            } else {
                if (let Some(mgr) <- sseManager) {
                    _sseManagers.add(sessionId, mgr)
                }
                _reasoningStepCounts.add(sessionId, 0)
                _toolCallSeqs.add(sessionId, 0)
                _activeRuns.add(sessionId, requestId)
                _activeRunStarts.add(sessionId, now)
                _lastSessionId = sessionId
            }
        }

        // 注册全局事件处理器（只注册一次）
        if (!_registered.load()) {
            registerGlobalHandlers()
            _registered.store(true)
            LogUtils.info("SSEEventBridge", "全局事件处理器已注册")
        }

        if (staleTakenOver) {
            LogUtils.error("SSEEventBridge", "已初始化（接管陈旧分槽）: sessionId=${sessionId}, requestId=${requestId}")
        } else if (conflict) {
            LogUtils.error("SSEEventBridge", "已初始化（检测到同槽并发，未接管分槽）: sessionId=${sessionId}, requestId=${requestId}")
        } else {
            LogUtils.info("SSEEventBridge", "已初始化，sessionId=${sessionId}, requestId=${requestId}")
        }
    }

    /// 当前毫秒时间戳（Unix epoch）。
    private static func nowMillis(): Int64 {
        (DateTime.now() - DateTime.UnixEpoch).toMilliseconds()
    }

    /**
     * 仅清理指定会话的分槽，不触碰并发中的另一路。
     * 在 agent.chat() 返回后由 WebMCPProtocol 调用。
     *
     * T-H2：按 requestId 定向清理 —— 槽里登记的归属与本次不符时**不删**，
     * 避免「先完成的一轮把后一轮的槽删掉」导致后一轮的事件全部丢失
     * （2026-11-22 事故日志 14846 的直接成因）。
     */
    public func clear(sessionId: String, requestId!: String = ""): Unit {
        var cleared = false
        synchronized(_mutex) {
            let owner = _activeRuns.get(sessionId).getOrDefault({ => "" })
            // owner 为空表示旧调用方未登记归属，此时按 sid 清理即可；
            // 否则只有归属本轮的 requestId 才允许清理。
            let owned = owner.isEmpty() || (owner == requestId)
            if (owned) {
                _sseManagers.remove(sessionId)
                _reasoningStepCounts.remove(sessionId)
                _toolCallSeqs.remove(sessionId)
                _activeRuns.remove(sessionId)
                _activeRunStarts.remove(sessionId)
                if (_lastSessionId == sessionId) {
                    _lastSessionId = ""
                }
                cleared = true
            }
            // _openToolCalls 的键带 sessionId 前缀，残留的成对信息不会串到别的会话，
            // 这里不做全表遍历，避免清理阶段引入额外锁竞争。
        }
        if (cleared) {
            LogUtils.info("SSEEventBridge", "已清理 sessionId=${sessionId}, requestId=${requestId}")
        } else {
            LogUtils.warn("SSEEventBridge", "跳过清理（非本轮持有）: sessionId=${sessionId}, requestId=${requestId}")
        }
    }

    /// 从事件携带的 agent 反查所属会话；非 SkillAwareAgent 走兜底 sessionId。
    private func resolveSessionId(agent: Agent, fallback: String): String {
        if (let Some(sa) <- (agent as SkillAwareAgent)) {
            let sid = sa.sessionId
            if (!sid.isEmpty()) {
                return sid
            }
        }
        return fallback
    }

    private func fallbackSessionId(): String {
        synchronized(_mutex) {
            return _lastSessionId
        }
    }

    private func managerFor(sid: String): ?SSEConnectionManager {
        synchronized(_mutex) {
            return _sseManagers.get(sid)
        }
    }

    /// 取本会话当前 ReAct 轮次序号（0 基），并把计数推进一格。
    private func advanceReasoningStep(sid: String): Int64 {
        var step: Int64 = 0
        synchronized(_mutex) {
            step = _reasoningStepCounts.get(sid).getOrDefault({ => 0 })
            _reasoningStepCounts.add(sid, step + 1)
        }
        return step
    }

    private func currentStep(sid: String): Int64 {
        var count: Int64 = 0
        synchronized(_mutex) {
            count = _reasoningStepCounts.get(sid).getOrDefault({ => 0 })
        }
        if (count > 0) {
            return count - 1
        }
        return 0
    }

    /// 分配一个新的工具调用 id（按会话并发安全）
    private func nextToolCallId(sid: String): String {
        var id = ""
        synchronized(_mutex) {
            let seq = _toolCallSeqs.get(sid).getOrDefault({ => 0 }) + 1
            _toolCallSeqs.add(sid, seq)
            id = "tool-call-${seq.toString()}"
        }
        return id
    }

    private func toolCallKey(sid: String, toolName: String): String {
        sid + "|" + toolName
    }

    private func registerToolCall(sid: String, toolName: String, toolCallId: String): Unit {
        synchronized(_mutex) {
            _openToolCalls.add(toolCallKey(sid, toolName), toolCallId)
        }
    }

    private func takeToolCall(sid: String, toolName: String): Option<String> {
        var id: Option<String> = None<String>
        synchronized(_mutex) {
            id = _openToolCalls.remove(toolCallKey(sid, toolName))
        }
        return id
    }

    /**
     * 工具入参 → JSON 对象文本。
     *
     * 前端 Tool 卡片展开后显示的就是这段入参；此前不下发入参，前端只能兜底成空对象，
     * 于是界面只显示 {"arguments": {}}。此处按 tool_request.cj 的既有做法逐项搬运。
     * 任何异常都回退为 "{}"，保证前端一定能 JSON.parse。
     */
    private func toolArgumentsJson(toolRequest: ToolRequest): String {
        try {
            let argsJo = JsonObject()
            for (kv in toolRequest.args) {
                argsJo.put(kv[0], kv[1])
            }
            return argsJo.toString()
        } catch (_: Exception) {
            return "{}"
        }
    }

    /**
     * 工具结果正文 → JSON 字符串文本（含转义）。
     *
     * 超长结果按 Rune 截断（复用 CharDeltaSplitter，避免按字节截断中文），
     * 并追加截断提示；转义一律走 JsonString(...).toString()（规范 D-6）。
     */
    private func toolResultJson(content: String): String {
        if (content.isEmpty()) {
            return JsonString("").toString()
        }
        let runeCount = Int64(content.toRuneArray().size)
        if (runeCount <= TOOL_RESULT_MAX_RUNES) {
            return JsonString(content).toString()
        }
        // CharDeltaSplitter.split 按 Rune 切分：[0] 即前 TOOL_RESULT_MAX_RUNES 个字符
        let head = CharDeltaSplitter.split(content, TOOL_RESULT_MAX_RUNES)[0]
        return JsonString("${head}…（结果过长已截断，共 ${runeCount.toString()} 字符）").toString()
    }

    /**
     * 注册全局事件处理器到 EventHandlerManager.global
     * ChatModelEndEvent：每次 LLM 调用完成时触发，推送 reasoning 到 SSE
     * ToolCallStartEvent/ToolCallEndEvent：工具调用状态推送
     */
    private func registerGlobalHandlers(): Unit {
        let manager = EventHandlerManager.global

        // ChatModelEndEvent 处理器：实时推送 reasoning_content 到 SSE
        let h1: ChatModelEndEventHandler = { evt =>
            let sid = instance.resolveSessionId(evt.agent, instance.fallbackSessionId())
            if (let Some(sseMgr) <- instance.managerFor(sid)) {
                // v28 韧性：不再以 hasConnection 作为前置条件。
                // pushMessage 会先把事件写入环形缓冲，即使此刻没有活跃订阅者
                // （前端断线 / 正在重连）也能在后续 /events 连接时被回放补发。
                if (!sid.isEmpty()) {
                    let stepCount = instance.advanceReasoningStep(sid)
                    // 推送 reasoning_content（逐字推送，替代原有整段推送）
                    if (let Some(reason) <- evt.chatResponse.message.reason) {
                        let reasoningId = "reasoning-sse-${stepCount.toString()}"
                        // 超长思维链动态调整 chunkSize（spec.md 5.3.1 规则 3）
                        let runeLen = Int64(reason.toRuneArray().size)
                        let dynamicChunkSize = CharDeltaSplitter.recommendChunkSize(runeLen, 30, 30000)
                        instance.pushReasoningStream(sseMgr, sid, reasoningId, reason, dynamicChunkSize, 30)
                    }
                    // 推送正文 content 增量（新增，design.md 2.2.2.3）
                    let content = evt.chatResponse.message.content
                    if (!content.isEmpty()) {
                        instance.pushContentStream(sseMgr, sid, content, 0)
                    }
                }
            }
        }
        manager.addHandler(h1)

        // ToolCallStartEvent 处理器：推送工具调用开始状态
        let h2: ToolCallStartEventHandler = { evt =>
            let sid = instance.resolveSessionId(evt.agent, instance.fallbackSessionId())
            if (let Some(sseMgr) <- instance.managerFor(sid)) {
                // v28 韧性：始终 pushMessage（写入缓冲 + 转发），不因当前无订阅者而丢弃
                if (!sid.isEmpty()) {
                    let toolName = evt.toolRequest.name
                    // 稳定的 toolCallId：前端凭它把 start/end 配对；键带 sid，跨会话同名工具不会串。
                    let toolCallId = instance.nextToolCallId(sid)
                    instance.registerToolCall(sid, toolName, toolCallId)
                    // 入参一并下发：否则前端 Tool 卡片展开只能兜底成 {"arguments": {}}
                    let argsJson = instance.toolArgumentsJson(evt.toolRequest)
                    let step = instance.currentStep(sid)
                    let data = "{\"toolName\":${JsonString(toolName).toString()},\"toolCallId\":${JsonString(toolCallId).toString()},\"status\":\"running\",\"arguments\":${argsJson},\"step\":${step.toString()}}"
                    sseMgr.pushMessage(sid, "tool-call-start", data)
                    LogUtils.debug("SSEEventBridge", "tool-call-start 已推送：${toolName}（${toolCallId}）")
                }
            }
            EventResponse.Continue
        }
        manager.addHandler(h2)

        // ToolCallEndEvent 处理器：推送工具调用完成状态 + 结果正文
        let h3: ToolCallEndEventHandler = { evt =>
            let sid = instance.resolveSessionId(evt.agent, instance.fallbackSessionId())
            if (let Some(sseMgr) <- instance.managerFor(sid)) {
                // v28 韧性：始终 pushMessage（写入缓冲 + 转发），不因当前无订阅者而丢弃
                if (!sid.isEmpty()) {
                    let toolName = evt.toolRequest.name
                    // 与 start 配对；若没有配对的 start（例如「工具不存在」在发 start 之前就返回），
                    // 仍生成一个新 id，前端会据此补出一张完整卡片，避免这次调用从界面上消失。
                    var toolCallId = ""
                    match (instance.takeToolCall(sid, toolName)) {
                        case Some(v) => toolCallId = v
                        case None => toolCallId = instance.nextToolCallId(sid)
                    }
                    // 真实状态：ToolResponse.isError 由 agent_task.doInvokeTool 在失败路径置位
                    let status = if (evt.toolResponse.isError) {
                        "failed"
                    } else {
                        "success"
                    }
                    let resultJson = instance.toolResultJson(evt.toolResponse.content)
                    let step = instance.currentStep(sid)
                    let data = "{\"toolName\":${JsonString(toolName).toString()},\"toolCallId\":${JsonString(toolCallId).toString()},\"status\":\"${status}\",\"result\":${resultJson},\"step\":${step.toString()}}"
                    sseMgr.pushMessage(sid, "tool-call-end", data)
                    LogUtils.debug("SSEEventBridge", "tool-call-end 已推送：${toolName}（${toolCallId}，status=${status}）")
                }
            }
        }
        manager.addHandler(h3)

        LogUtils.info("SSEEventBridge", "已注册3个全局事件处理器（ChatModelEnd/ToolCallStart/ToolCallEnd）")
    }

    /**
     * 逐字推送 reasoning_content（思维链）
     *
     * 将完整的 reasoning_content 拆分为逐字增量，通过多个 reasoning-delta SSE 事件推送，
     * 模拟大模型逐字输出效果。
     *
     * 仓颉规范约束（已复核 design.md D-1/D-2/D-6）：
     * 1. sleep 接收 Duration 而非 Int64，必须写 sleep(Duration.millisecond * intervalMs)。
     *    参考 WebMCPProtocol.cj:1276 现有写法 sleep(Duration.second * 15)。
     * 2. JSON 转义责任：推送 reasoning-delta 前，增量字符串必须经过 JSON 转义。
     *    禁止使用手工 replace 链（遗漏 Unicode 控制字符 \u0000-\u001F，存在注入风险）。
     *    应使用仓颉标准库的 JsonString(value).toString() 进行标准化转义。
     * 3. 默认参数位置：chunkSize: Int64 = 5 和 intervalMs: Int64 = 30 为带默认值参数，
     *    必须排在无默认值参数（sseMgr, sessionId, reasoningId, reason）之后，当前签名满足此约束。
     *
     * 事件序列：reasoning-start → N × reasoning-delta（间隔 intervalMs）→ reasoning-end
     *
     * 参数：
     * - sseMgr: SSE 连接管理器
     * - sessionId: 会话 ID
     * - reasoningId: 思维链块唯一标识（格式 reasoning-sse-{stepCount}）
     * - reason: 完整 reasoning_content
     * - chunkSize: 每块最大字符数（按 Rune 计数），默认 5
     * - intervalMs: 推送间隔（毫秒），默认 30
     */
    public func pushReasoningStream(
        sseMgr: SSEConnectionManager,
        sessionId: String,
        reasoningId: String,
        reason: String,
        chunkSize: Int64,
        intervalMs: Int64
    ): Unit {
        // 前置条件检查：无会话上下文则跳过
        // v28：不再要求「存在活跃订阅者」——pushMessage 会先把事件写入环形缓冲，
        // 即使前端此刻断线，重连后也能经 /events 回放补发，保证思维链不丢失。
        if (sessionId.isEmpty()) {
            LogUtils.warn("SSEEventBridge", "pushReasoningStream 跳过：sessionId 为空")
            return
        }

        // 前置条件检查：reason 为空则只推送 start + end
        if (reason.isEmpty()) {
            // step：ReAct 轮次序号（0 基）。前端据此在多轮回复之间切出轮次边界，
            // 从而把每轮「思维链 + 回答」渲染成独立气泡。
            let step = this.currentStep(sessionId)
            let startData = "{\"id\":\"${reasoningId}\",\"step\":${step.toString()}}"
            sseMgr.pushMessage(sessionId, "reasoning-start", startData)
            let endData = "{\"id\":\"${reasoningId}\",\"step\":${step.toString()}}"
            sseMgr.pushMessage(sessionId, "reasoning-end", endData)
            return
        }

        // 推送 reasoning-start
        let step = this.currentStep(sessionId)
        let startData = "{\"id\":\"${reasoningId}\",\"step\":${step.toString()}}"
        sseMgr.pushMessage(sessionId, "reasoning-start", startData)

        // 使用 CharDeltaSplitter 拆分 reason 为逐字增量数组
        let chunks = CharDeltaSplitter.split(reason, chunkSize)
        var idx: Int64 = 0
        while (idx < Int64(chunks.size)) {
            // v28：不再因无活跃订阅者而中断推送——继续 pushMessage（写入缓冲），
            // 待前端重连后经 /events 回放补发，避免思维链因瞬时断线而永久丢失。
            let delta = chunks[idx]
            // 仓颉规范 D-6：JSON 转义使用 JsonString(value).toString() 标准化转义
            let escapedDelta = JsonString(delta).toString()
            let deltaData = "{\"id\":\"${reasoningId}\",\"reasoning\":${escapedDelta}}"
            sseMgr.pushMessage(sessionId, "reasoning-delta", deltaData)

            // 仓颉规范 D-2：sleep 接收 Duration，必须写 sleep(Duration.millisecond * intervalMs)
            if (idx < Int64(chunks.size) - 1) {
                sleep(Duration.millisecond * intervalMs)
            }

            idx++
        }

        // 推送 reasoning-end
        let endData = "{\"id\":\"${reasoningId}\"}"
        sseMgr.pushMessage(sessionId, "reasoning-end", endData)

        LogUtils.debug("SSEEventBridge", "pushReasoningStream 完成：reasoningId=${reasoningId}，块数=${idx.toString()}，总长度=${reason.size.toString()}")
    }

    /**
     * 推送正文 content 增量（response.output_text.delta）
     *
     * 将正文 content 拆分为增量块，通过 response.output_text.delta SSE 事件实时推送。
     * delta 为正文增量字符串（非完整正文），前端需累加拼接为完整正文。
     *
     * 仓颉规范约束（已复核 design.md D-3/D-6）：
     * 1. 默认参数位置：outputIndex: Int64 = 0 为带默认值参数，排在无默认值参数
     *    （sseMgr, sessionId, content）之后，满足仓颉默认参数约束。
     * 2. JSON 转义责任：推送 response.output_text.delta 前，增量字符串 delta 必须经过
     *    JSON 转义。禁止使用手工 replace 链（遗漏 Unicode 控制字符 \u0000-\u001F，
     *    存在注入风险）。应使用仓颉标准库的 JsonString(value).toString() 标准化转义。
     *
     * data 字段格式：{"output_index":${outputIndex},"delta":${escapedDelta}}
     * 参考 AIController.cj:212-214 现有实现。
     *
     * 参数：
     * - sseMgr: SSE 连接管理器
     * - sessionId: 会话 ID
     * - content: 正文 content（完整或增量，取决于调用场景）
     * - outputIndex: 正文输出索引，默认 0
     */
    public func pushContentStream(
        sseMgr: SSEConnectionManager,
        sessionId: String,
        content: String,
        outputIndex: Int64
    ): Unit {
        // 前置条件检查：无会话上下文则跳过
        // v28：不再要求「存在活跃订阅者」——pushMessage 会先把事件写入环形缓冲，
        // 即使前端此刻断线，重连后也能经 /events 回放补发，保证正文不丢失。
        if (sessionId.isEmpty()) {
            LogUtils.warn("SSEEventBridge", "pushContentStream 跳过：sessionId 为空")
            return
        }

        // 前置条件检查：content 为空则不推送
        if (content.isEmpty()) {
            return
        }

        // 使用 CharDeltaSplitter 拆分 content 为增量块
        let chunks = CharDeltaSplitter.split(content, 5)
        var idx: Int64 = 0
        while (idx < Int64(chunks.size)) {
            // v28：不再因无活跃订阅者而中断推送——继续 pushMessage（写入缓冲），
            // 待前端重连后经 /events 回放补发，避免正文因瞬时断线而永久丢失。
            let delta = chunks[idx]
            // 仓颉规范 D-6：JSON 转义使用 JsonString(value).toString() 标准化转义
            let escapedDelta = JsonString(delta).toString()
            // data 格式：{"output_index":${outputIndex},"delta":${escapedDelta},"step":N}
            // 参考 AIController.cj:212-214 现有实现
            // step：ReAct 轮次序号（0 基）；某轮思维链为空时前端靠它切出正确的轮次边界
            let step = this.currentStep(sessionId)
            let deltaData = "{\"output_index\":${outputIndex.toString()},\"delta\":${escapedDelta},\"step\":${step.toString()}}"
            sseMgr.pushMessage(sessionId, "response.output_text.delta", deltaData)

            idx++
        }

        LogUtils.debug("SSEEventBridge", "pushContentStream 完成：outputIndex=${outputIndex.toString()}，块数=${idx.toString()}")
    }
}