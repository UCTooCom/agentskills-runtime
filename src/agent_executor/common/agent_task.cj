/*
 * Copyright (c) Huawei Technologies Co., Ltd. 2024-2025. All rights reserved.
 */
package magic.agent_executor.common

import magic.agent.base.AgentOp
import magic.core.agent.*
import magic.core.message.*
import magic.core.model.*
import magic.core.tool.*
import magic.core.interaction.*
import magic.core.rag.RetrieverMode
import magic.config.Config
import magic.compactor.SimpleToolCompactor
// 仅用于向下转型取「技能级提示词 profile 候选链」；agent_executor → magic.skill
// 是既有依赖（见 dag_scheduler.cj / dag_team_orchestrator.cj 的同款 import），不构成循环。
import magic.skill.SkillAwareAgent
import magic.jsonable.ToJsonValue
import magic.log.LogUtils
import magic.interaction.*
import magic.model.ModelUtils
import magic.tool.{SimpleToolFilter, AgentAsTool, SubAgentMode}
import magic.prompt.Template

import std.collection.{ArrayList, ArrayDeque, HashMap, any, map, collectArray}
import std.sync.AtomicBool
import std.convert.*  // Int64.tryParse（工具自身 timeout 的字符串形态）
import stdx.encoding.json.{JsonValue, JsonInt, JsonString}  // ToolRequest.args 的值类型

/**
 * ToolCallCheckStatus represents the status of a tool call check.
 */
private enum ToolCallCheckStatus {
    | Normal
    | Warning(String)
    | Hijack(ToolResponse)
    | Stop(ToolResponse)
}

/**
 * AgentTask represents a task that is being executed by an agent executor.
 * It contains the agent, the request, and execution information.
 */
public open class AgentTask {
    public let agent: Agent

    public let request: AgentRequest

    /**
     * Information during the execution
     */
    public let execution: AgentExecutionInfo

    /**
     * A cache for tool results for compacting tool invocation results
     */
    private let toolResultCache = ToolResultCache()

    /**
     * A cache for tool requests for checking invalid tool calls, e.g., repeating tool calls
     */
    private let toolRequestCache = ArrayDeque<ToolRequest>()

    /**
     * Create a new AgentTask with the given agent and request.
     * If `initPrompt` is true, it will initialize the messageList with system and user messages.
     */
    protected init(agent: Agent, request: AgentRequest) {
        this.agent = agent
        this.request = request
        this.execution = AgentExecutionInfo(agent, request)
        if (request.verbose) {
            initVerboseEventHandlers(this.request, this.execution)
        }
    }

    /**
     * 工具结果压缩用的提示词 profile 候选链。
     *
     * 技能感知型 agent（`SkillAwareAgent`）会把已注册的技能名前置，
     * 从而命中 `<promptsDir>/tool-summarize.user.<技能名>.md`；
     * 非技能感知型 agent 退回 `agent.name`（即改动前的行为）。
     * 背景见 `SkillAwareAgent.promptProfileCandidates` 的注释。
     */
    private static func resolvePromptProfile(agent: Agent): String {
        match (agent as SkillAwareAgent) {
            case Some(saa) => return saa.promptProfileCandidates()
            case None => return agent.name
        }
    }

    private static func initVerboseEventHandlers(request: AgentRequest, execution: AgentExecutionInfo): Unit {
        let manager = EventHandlerManager()
        // dispatched subagents (e.g., react workers of the plan-react executor) will not set verbose event handlers
        // because the they inherit the verbose event handlers from the request
        if (!request.dispatchToSubagent) {
            manager.addHandler { evt: ToolCallStartEvent =>
                execution.events.put(evt)
                Continue
            }
            manager.addHandler { evt: NotifyEvent =>
                execution.events.put(evt)
            }
        }
        // If event handlers exist, add new handlers, and update the request
        // Note new handlers will be added before existed handlers
        if (let Some(object) <- request.eventHandlerManager) {
            manager.merge((object as EventHandlerManager).getOrThrow())
        }
        request.eventHandlerManager = manager
    }

    /**
     * Whether the task is stopped by an early-stop tool
     */
    private var _stopInfo: Option<EarlyStopInfo> = None

    protected prop stopInfo: Option<EarlyStopInfo> {
        get() {
            // If the task is already stopped, return the stop info
            if (let Some(info) <- this._stopInfo) {
                return info
            }
            // Check whether the first task is cancelled by the user
            // TODO: only async tasks check the cancellation status
            if (let Some(firstTask) <- AgentTaskStackUtils.first()) {
                if (firstTask.execution.hasPendingCancellation) {
                    // If the first task is cancelled, we stop this task as well
                    throw AgentCancelException()
                }
            }
            this._stopInfo
        }
    }

    /**
     * Stop the task with the given reason and result.
     * The task will be marked as stopped.
     */
    protected func stop(reason: EarlyStopReason, result!: String, log!: String = ""): Unit {
        // Already stopped
        if (this._stopInfo.isSome()) {
            LogUtils.error(agent.name, "Task already stopped, ignore the stop request")
            return
        }
        this._stopInfo = EarlyStopInfo(reason, result: result)
        if (!log.isEmpty()) {
            LogUtils.info(agent.name, log)
        }
        LogUtils.info(agent.name, "Early stopped: ${reason}; with result: ${result}")
    }

    /**
     * The builtin tool to view the detailed results stored in the cache
     */
    private var _resultViewerTool: Option<Tool> = None

    private prop resultViewerTool: Tool {
        get() {
            if (let Some(tool) <- this._resultViewerTool) {
                return tool
            } else {
                let tool = BuiltinToolUtils.buildToolResultViewerTool(this.toolResultCache)
                this._resultViewerTool = tool
                return tool
            }
        }
    }

    /**
     * The builtin tool of dynamic RAG
     */
    private var _retrieverTool: Option<Tool> = None

    private prop retrieverTool: Tool {
        get() {
            if (let Some(tool) <- this._retrieverTool) {
                return tool
            } else {
                let tool = BuiltinToolUtils.buildRetrieverTool(this)
                this._retrieverTool = tool
                return tool
            }
        }
    }

    /**
     * Get available and related tools for the current request
     */
    var _availableTools: Option<Array<Tool>> = None
    protected prop availableTools: Array<Tool> {
        get() {
            if (let Some(tools) <- this._availableTools) {
                return tools
            }
            // Filter tools based on the request
            let tools = ArrayList<Tool>(
                agent.toolManager.filterTool(
                    request.question,
                    SimpleToolFilter(agent.model, number: request.maxTool)
                )
            )
            // If any tool is compactable, we add the result viewer tool
            // to the available tools, so that the tool results can be viewed
            if (tools |> any { tool => (tool.extra.get("compactable") ?? "false") == "true" }) {
                // Add the result viewer tool to the tools
                tools.add(this.resultViewerTool)
            }
            if (let Some(rt) <- this.agent.retriever) {
                if (rt.mode == RetrieverMode.Dynamic) {
                    tools.add(this.retrieverTool)
                }
            }
            this._availableTools = tools.toArray()
            return this._availableTools.getOrThrow()
        }
    }

    //-------------------------------------------------------------------------------------
    // Two important methods must be called before and after the task execution
    protected func begin(): Unit {
        LogUtils.info("${this.agent.name} runs")
        AgentTaskStackUtils.push(this)
    }

    protected func end(): Unit {
        if (this.request.verbose) {
            this.execution.events.close()
        }
        AgentTaskStackUtils.pop()
    }

    //-------------------------------------------------------------------------------------
    /**
     * Note that: Agents ALWAYS call this method to use the LLM
     */
    protected func chatLLM(messages: MessageList,
                           stop!: Option<Array<String>> = None,
                           tools!: Array<Tool> = []): ChatResponse {
        if (this.stopInfo.isSome()) {
            throw AgentCancelException()
        }
        match (AgentOp.chatLLM(this.agent, messages, stop: stop, tools: tools, forRequest: this.request)) {
            case Some(resp) => resp
            case None =>
                let info = "Terminated because of invalid chat model response."
                this.stop(EarlyStopReason.EventHandlerTerminated, result: info)
                return ChatResponse("Event Handler", Message.assistant(info))
        }
    }

    //-------------------------------------------------------------------------------------

    private func findTool(name: String): Option<Tool> {
        if (name == RetrieverTool.NAME) {
            return this.retrieverTool
        } else if (name == ToolResultViewerTool.NAME) {
            return this.resultViewerTool
        } else {
            return this.agent.toolManager.findTool(name)
        }
    }

    /**
     * Check whether the tool call is valid
     * Return None if the tool call is valid, otherwise return the error message
     */
    private func checkToolCall(toolRequest: ToolRequest): ToolCallCheckStatus {
        if (!Config.enableToolCallCheck) {
            return ToolCallCheckStatus.Normal
        }
        // Cascading checking with Short-circuit evaluation
        let warning = this.checkSameToolCall(toolRequest) ??
                      (this.checkRepeatedToolCall(toolRequest) ?? "")

        // Add the tool request to the cache, and only the last 10 tool requests are cached
        if (this.toolRequestCache.size > 10) {
            this.toolRequestCache.removeFirst()
        }
        this.toolRequestCache.addLast(toolRequest)

        if (warning == "") {
            return ToolCallCheckStatus.Normal
        }
        // If there is a warning, we call event handlers
        match (AgentOp.handle(event: ToolCallRepeatEvent(this.agent, toolRequest),
                              forRequest: this.request)) {
            case EventResponse.Continue =>
                return ToolCallCheckStatus.Warning(warning)
            case EventResponse.Continue(resp) =>
                return ToolCallCheckStatus.Hijack(resp)
            case EventResponse.Terminate(resp) =>
                return ToolCallCheckStatus.Stop(resp)
        }
    }

    /**
     * Check if the tool is exactly repeated
     */
    private func checkSameToolCall(toolRequest: ToolRequest): Option<String> {
        if (let Some(lastToolRequest) <- this.toolRequestCache.last) {
            if (lastToolRequest.toString() == toolRequest.toString()) {
                let msg = "Warning: Detected repeated tool `${toolRequest.name}` calls with identical parameters. AVOID redundant tool calls. Reuse prior results if inputs match. If repetition is needed, state the reason briefly. Proceed efficiently."
                LogUtils.debug(msg)
                return msg
            }
        }
        return None
    }

    /**
     * Check if the tool is called repeatedly
     */
    private func checkRepeatedToolCall(toolRequest: ToolRequest): Option<String> {
        let lastToolRequests = this.toolRequestCache.toArray()
        var sameCount = 0
        for (i in (lastToolRequests.size-1)..=0:-1) { // Iterate from the end to the beginning
            if (lastToolRequests[i].name == toolRequest.name) {
                sameCount += 1
            } else {
                return None
            }
            if (sameCount >= 2) { // If the tool is called more than 4 times, consider it as repeated
                let msg = "Warning: Detected repeated tool `${toolRequest.name}` calls. Consolidate inputs and invoke the tool once with comprehensive arguments to improve efficiency. If repetition is needed, state the reason briefly."
                LogUtils.debug(msg)
                return msg
            }
        }
        return None
    }

    /**
     * Run the tool and return observation messages
     */
    protected func invokeTool(toolRequest: ToolRequest): String {
        if (this.stopInfo.isSome()) {
            throw AgentCancelException()
        }
        // Check the tool call request
        // If there is a warning and its event handler hijacks the request, return the result
        let warningOpt: Option<String> = match (this.checkToolCall(toolRequest)) {
            case ToolCallCheckStatus.Normal => None
            case ToolCallCheckStatus.Warning(msg) => msg
            case ToolCallCheckStatus.Hijack(resp) =>
                AgentOp.handle(event: ToolCallEndEvent(this.agent, toolRequest, resp), forRequest: this.request)
                return resp.content
            case ToolCallCheckStatus.Stop(resp) =>
                this.stop(
                    EarlyStopReason.EventHandlerTerminated,
                    result: resp.content,
                    log: "Terminated by repeated tool call event handler"
                )
                AgentOp.handle(event: ToolCallEndEvent(this.agent, toolRequest, resp), forRequest: this.request)
                return resp.content
        }
        // Now, the normal process of calling a tool
        let toolResponse = this.doInvokeTool(toolRequest)
        // Call event handlers
        AgentOp.handle(event: ToolCallEndEvent(this.agent, toolRequest, toolResponse), forRequest: this.request)
        // If there is a warning, add it to the result to guide the agent
        if (let Some(warning) <- warningOpt) {
            return "${warning}\n\nResult of the tool:\n${toolResponse.content}"
        } else {
            return toolResponse.content
        }
    }

    /**
     * L2 工具执行超时兜底（2026-11-28；2026-11-29 改为分档 + 与工具自身 timeout 取大）。
     *
     * 把普通工具的 invoke 放进 spawn+Future 并设超时：超时即 cancel 读线程并降级返回
     * isError=true 的 ToolResponse，避免任何卡死工具（cli_execute psql 交互态、file_search 大文件）
     * 永久阻塞 invokeTool → agent.chat() → 整个 LRT 首回合。
     *
     * 超时上限 = max(档位上限, 工具自身 timeout + 宽限)，再受硬上限约束（见 effectiveToolTimeout）。
     * 取「较大者」的理由：L2 只兜「永远不返回」的死锁，不该抢工具自己的截止权——
     * cli_execute 允许模型传 timeout=300 跑构建，旧的固定 120s 会把这类合法长任务砍掉。
     *
     * 异常语义：TimeoutException 在此转换为降级响应；其它异常（ToolException / AgentCancelException /
     * 任意 Exception）原样重抛，交回 doInvokeTool 现有 catch 链处理，保持既有行为不变。
     */
    private func invokeToolWithTimeout(tool: Tool, toolRequest: ToolRequest): ToolResponse {
        let effective = this.effectiveToolTimeout(tool, toolRequest)
        let tier = this.toolTimeoutTier()
        let toolFuture: Future<ToolResponse> = spawn {
            => tool.invoke(toolRequest.args)
        }
        try {
            return toolFuture.get(Duration.second * effective)
        } catch (ex: TimeoutException) {
            toolFuture.cancel()
            LogUtils.warn("Tool `${toolRequest.name}` timed out after ${effective}s (L2 invoke timeout, tier=${tier}), degraded to error observation")
            return ToolResponse(
                "Tool `${toolRequest.name}` timed out after ${effective}s " +
                "(L2 invoke timeout). The tool may still be running; do not rely on its result.",
                isError: true
            )
        }
    }

    /**
     * 当前执行所属的档位（normal / chat / lrt）。
     *
     * 判定顺序：lrtTaskId 非空 → lrt（回合语义最具体，优先于显式声明位）；
     * 否则取 AgentRequest.toolInvokeTier（聊天入口显式标记的 chat 档）；
     * 未声明 → normal（子 agent / 内部执行）。
     */
    private func toolTimeoutTier(): String {
        if (this.request.lrtTaskId.isSome()) {
            return "lrt"
        }
        match (this.request.toolInvokeTier) {
            case Some(t) => t
            case None => "normal"
        }
    }

    /**
     * 本次工具调用的实际超时上限（秒）。
     *
     * = max(档位上限, 工具自身 timeout + 宽限)，再受硬上限 toolInvokeTimeoutMax 约束。
     * 档位上限来自 Config.toolInvokeTimeoutFor（三档：normal / chat / lrt）。
     */
    private func effectiveToolTimeout(tool: Tool, toolRequest: ToolRequest): Int64 {
        var effective = Config.toolInvokeTimeoutFor(this.toolTimeoutTier())
        let own = AgentTask.declaredToolTimeout(tool, toolRequest)
        if (own > 0) {
            let candidate = own + Config.toolInvokeTimeoutGrace
            if (candidate > effective) {
                effective = candidate
            }
        }
        if (effective > Config.toolInvokeTimeoutMax) {
            effective = Config.toolInvokeTimeoutMax
        }
        effective
    }

    /**
     * 工具自己声明的超时秒数（0 表示未声明）。
     *
     * 两个来源：
     * 1. 工具元数据 tool.extra["timeoutSeconds"]——任意工具可显式声明自己的截止时间
     *    （单位固定为秒），优先级最高；
     * 2. 工具入参里的 timeout 字段——cli_execute / python_execute 等按「秒」声明
     *    截止时间的工具（模型可直接传 timeout=600 跑构建）。
     *
     * ⚠️ 单位不能想当然：同一个 "timeout" 键在不同工具里单位不同——
     * cli_execute / python_execute 是**秒**，http_tool 是**毫秒**（默认 30000）。
     * 毫秒当成秒会把 L2 的上限放大 1000 倍（30 秒的工具被当成 8 小时），
     * 于是 L2 反而不再兜底。因此这里按工具自己的参数描述判定单位。
     */
    private static func declaredToolTimeout(tool: Tool, toolRequest: ToolRequest): Int64 {
        let declared = tool.extra.get("timeoutSeconds")
        if (let Some(v) <- declared) {
            let parsed = AgentTask.parseSeconds(v)
            if (parsed > 0) {
                return parsed
            }
        }
        let argTimeout = toolRequest.args.get("timeout")
        if (let Some(v) <- argTimeout) {
            let raw = AgentTask.timeoutValueFromJson(v)
            if (raw > 0) {
                if (AgentTask.timeoutUnitIsMilliseconds(tool)) {
                    return raw / 1000
                }
                return raw
            }
        }
        0
    }

    /**
     * 工具的 timeout 参数单位是否为毫秒。
     *
     * 判据是工具**自己**的参数描述——那是单位唯一的声明处
     * （"Timeout in seconds" / "Optional timeout in milliseconds"）。
     * 描述缺失或不含单位时按秒处理（多数工具如此，且秒制更保守）。
     */
    private static func timeoutUnitIsMilliseconds(tool: Tool): Bool {
        for (p in tool.parameters) {
            if (p.name == "timeout") {
                return p.description.toAsciiLower().contains("millisecond")
            }
        }
        false
    }

    /**
     * 从工具入参值里取 timeout 的原始数值（取不到返回 0）。
     *
     * 兼容两种形态：JSON 数字（模型按 schema 给的正常形态）与字符串数字。
     * ⚠️ 返回的是**原始值**，单位由工具自己声明（秒 or 毫秒），
     * 换算见 declaredToolTimeout。
     */
    private static func timeoutValueFromJson(value: JsonValue): Int64 {
        match (value) {
            case jInt: JsonInt => jInt.getValue()
            case jStr: JsonString => AgentTask.parseSeconds(jStr.getValue())
            case _ => 0
        }
    }

    /// 字符串 → 秒数（解析失败返回 0）
    private static func parseSeconds(raw: String): Int64 {
        match (Int64.tryParse(raw.trimAscii())) {
            case Some(n) => n
            case None => 0
        }
    }

    /**
     * Invoke the tool and return the result
     *
     * 返回 ToolResponse 而非纯 String：失败路径必须带上 isError=true，
     * 否则 ToolCallEndEvent 的消费方（SSE 桥接到前端工具卡片）永远只能看到 success。
     * 注意：返回内容字符串本身不变，LLM 观察到的结果不受影响。
     */
    private func doInvokeTool(toolRequest: ToolRequest): ToolResponse {
        // Find the tool
        let toolOpt = this.findTool(toolRequest.name)
        if (toolOpt.isNone()) {
            // LLM generate invalid tool calling?
            let names = this.agent.toolManager.tools |> map { t => t.name } |> collectArray
            return ToolResponse("Tool `${toolRequest.name}` not found in ${names}", isError: true)
        }
        let tool = toolOpt.getOrThrow()
        match (AgentOp.handle(event: ToolCallStartEvent(this.agent, toolRequest), forRequest: this.request)) {
            case EventResponse.Continue => () // Do nothing
            case EventResponse.Continue(resp) =>
                return resp
            case EventResponse.Terminate(resp) =>
                let toolResult = resp.content
                this.stop(
                    EarlyStopReason.EventHandlerTerminated,
                    result: toolResult,
                    log: "Terminated by tool call event handler"
                )
                return ToolResponse(toolResult)
        }
        // Invoke the tool
        //
        // L2 工具超时降级（2026-11-28，见 specs/long-running-task/problem-analysis-20261128-cli-execute-blocked.md）：
        // 原来的 tool.invoke 是同步直调，任何工具卡死（cli_execute 的 psql 交互态、file_search 大文件）
        // 都会让 invokeTool 永不返回 → agent.chat() 挂起 → 整个 LRT 首回合静默卡死。
        // 现在把「普通工具」调用放进 spawn+Future 并设超时；超时即 cancel + 降级返回 isError=true，
        // 让 ReAct 能继续推进。AgentAsTool 保持原路径（嵌套 agent 有自己的步数/取消控制）。
        // 注意：spawn 闭包不能捕获可变 var；tool / toolRequest 均为 let，安全。
        let toolResponse = try {
            if (tool is AgentAsTool) {
                // If the tool is an agent, we invoke the agent
                this.invokeAgentAsTool(toolRequest, (tool as AgentAsTool).getOrThrow())
            } else {
                // Normal tool invocation —— 带 L2 超时兜底（见 invokeToolWithTimeout）
                this.invokeToolWithTimeout(tool, toolRequest)
            }
        } catch (ex: AgentCancelException) {
            throw ex // throw the exception to the upper level to cancel the execution
        } catch (ex: ToolException) {
            return ToolResponse("Tool `${toolRequest.name}` did not run successfully. Reason: ${ex.reason}", isError: true)
        } catch (ex: Exception) {
            let strBuilder = StringBuilder()
            for (ste in ex.getStackTrace()) {
                strBuilder.append("${ste.fileName}:${ste.lineNumber} ${ste.methodName}\n")
            }
            return ToolResponse("Fail to invoke the tool with exception `${strBuilder}`", isError: true)
        }
        // Save the tool result
        var toolResult = toolResponse.content
        // Check whether the tool has special attributes
        if ((tool.extra.get("compactable") ?? "false") == "true" &&
            toolResult.size > Config.toolResultCompactThreshold) {
            // If the tool is compactable, we can compact its result
            let compactor = SimpleToolCompactor(ChatModelWrapper(this), profile: AgentTask.resolvePromptProfile(this.agent))
            let summary = compactor.compact(toolRequest, toolResponse)
            // Put the compacted results to the cache
            toolResult = this.toolResultCache.put(
                toolRequest: toolRequest,
                toolResponse: toolResponse,
                compactedResult: summary
            )
        }
        // If the tool is terminal, we stop the execution
        if ((tool.extra.get("terminal") ?? "false") == "true") {
            this.stop(
                EarlyStopReason.ToolTerminated,
                result: toolResult,
                log: "Tool `${tool.name}` terminates the task"
            )
        }
        // 调用成功：保留工具自身的 isError（内置工具或 MCP 工具可能已置位），
        // compact 后内容变化但成败判定不变
        return ToolResponse(toolResult, isError: toolResponse.isError)
    }

    /**
     * Invoke an subagent
     */
    protected func invokeAgentAsTool(toolRequest: ToolRequest, tool: AgentAsTool): ToolResponse {
        // Fetch the question for the sub-agent
        let questionToSubAgent = if (toolRequest.args.size == 1) {
            // The agent tool must receive a string
            toolRequest.args["question"].asString().getValue()
        } else {
            throw ToolException("Agent as tool with invalid arguments")
        }
        // Prepare the request for the sub-agent
        let subRequest = AgentRequest(
            questionToSubAgent,
            verbose: this.request.verbose,
            maxTool: this.request.maxTool
        )
        match (tool.mode) {
            case SubAgentMode.WithContext =>
                // The sub-agent inherits the full context from the parent agent
                //    conversation: None, // Conversation is not inherited?
                subRequest.parentContext = this.execution.steps
            case SubAgentMode.Isolated =>
                () // The sub-agent executes independently without any context from the main agent
        }

        // Inherit the event handlers
        subRequest.eventHandlerManager = this.request.eventHandlerManager
        // Inherit the event stream
        subRequest.eventStream = this.request.eventStream
        // Mark the request as dispatched to a subagent
        subRequest.dispatchToSubagent = true

        let resp = match (AgentOp.handle(event: SubAgentStartEvent(tool.agent, subRequest))) {
            case EventResponse.Continue => tool.agent.chat(subRequest)
            case EventResponse.Continue(r) => r
            case EventResponse.Terminate(r) =>
                this.stop(
                    EarlyStopReason.EventHandlerTerminated,
                    result: r.content,
                    log: "Terminated by sub-agent end event handler"
                )
                r
        }
        AgentOp.handle(event: SubAgentEndEvent(tool.agent, subRequest, resp))
        return ToolResponse(resp.content)
    }

    //-------------------------------------------------------------------------------------

    /**
     * Call the notify event handler
     */
    protected func notify(tag: Tag, content: String): Unit {
        if (this.request.verbose) {
            AgentOp.handle(event: NotifyEvent(this.agent, tag, content), forRequest: this.request)
        }
    }

    /**
     * Handle the agent step event
     */
    protected func handleAgentStepEvent(): Unit {
        AgentOp.handle(event: AgentStepEvent(this.agent, this.request, this.execution.stepMessages))
    }
}
