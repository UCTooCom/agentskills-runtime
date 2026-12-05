/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.bridge

import magic.core.agent.{AgentExecution, AgentResponse}
import magic.core.message.{Message, MessageList, MessageRole}
import magic.app.models.uctoo.AgentContextsPO
import magic.app.services.uctoo.AgentContextsService
import magic.app.core.response.APIResult
import magic.log.LogUtils
import std.collection.ArrayList
import stdx.encoding.json.{JsonValue, JsonObject, JsonArray, JsonString}
import std.time.DateTime

public class CheckpointManager {
    private let contextsService = AgentContextsService()

    /**
     * 保存检查点（**不带会话分区**）。
     *
     * 保留给 lrt / crontab 等既有调用方：它们用 taskId 表达自己的归集维度，
     * 且历史上从未写入 `task_id` 列，这里保持原样以免改变其行为。
     *
     * 聊天链路请改用 5 参重载（带 sessionId / userId），否则历史无法按会话隔离。
     */
    public func saveCheckpoint(agentId: String, execution: AgentExecution, taskId: Option<String>): String {
        saveCheckpointInternal(agentId, execution, taskId, "", "")
    }

    /**
     * 保存检查点（按会话分区，REQ-UTC-13）。
     *
     * 分区键落库方式（**零 DDL 变更**，复用 agent_contexts 已有列）：
     *   - `task_id`  ← sessionId（会话隔离维度）
     *   - `creator`  ← userId（身份隔离维度）
     *
     * 2026-11-22 事故 D2：`CheckpointManager` 此前只按 `agentId` 存取 checkpoint，
     * 读取端 `loadLatestCheckpoint(agentId)` 取「该 agent 最近一条」——
     * 同一 MAIN agent 下所有用户共享同一份"最近一轮"，下一轮必然载入他人历史。
     *
     * 参数：
     *   - sessionId: 会话隔离键；为空则**不保存**（宁可丢历史，也不写不可分区的行）
     *   - userId:    用户标识；为空则不写 creator（读取端按 task_id 过滤仍安全）
     */
    public func saveCheckpoint(
        agentId: String,
        execution: AgentExecution,
        taskId: Option<String>,
        sessionId: String,
        userId: String
    ): String {
        if (sessionId.isEmpty()) {
            LogUtils.warn("CheckpointManager", "跳过检查点保存：sessionId 为空（不写入不可分区的历史）")
            return ""
        }
        if (!isSafePartitionKey(sessionId)) {
            LogUtils.warn("CheckpointManager", "跳过检查点保存：sessionId 含非法字符")
            return ""
        }
        saveCheckpointInternal(agentId, execution, taskId, sessionId, userId)
    }

    /**
     * 检查点落库内部实现。
     *
     * `sessionId` 非空时写入 `task_id`（会话分区），`userId` 非空时写入 `creator`（身份分区）。
     * 两列都是 agent_contexts 既有列，**不新增 DDL**。
     */
    private func saveCheckpointInternal(
        agentId: String,
        execution: AgentExecution,
        taskId: Option<String>,
        sessionId: String,
        userId: String
    ): String {
        try {
            let messagesJson = serializeMessages(execution.messages)
            let metadata = JsonObject()
            metadata.put("taskId", if (let Some(t) <- taskId) { JsonString(t) } else { JsonString("") })
            metadata.put("chatRound", JsonString(execution.chatRound.toString()))
            metadata.put("savedAt", JsonString(DateTime.now().toString()))
            if (!sessionId.isEmpty()) {
                metadata.put("sessionId", JsonString(sessionId))
            }

            let po = AgentContextsPO()
            po.agentId = agentId
            po.messages = Some(messagesJson)
            po.metadata = Some(metadata.toString())
            if (!sessionId.isEmpty()) {
                po.taskId = Some(sessionId)
            }
            if (!userId.isEmpty()) {
                // create() 只在 creator 为空时才填 creatorId，故这里显式写死后不会被覆盖。
                po.creator = Some(userId)
            }

            let result = contextsService.create(po, agentId)
            if (result.success) {
                if (let Some(data) <- result.data) {
                    LogUtils.info("CheckpointManager", "检查点已保存: agentId=${agentId}, contextId=${data.id}, partitioned=${!sessionId.isEmpty()}")
                    return data.id
                }
            }
            let reasonStr = match (result.reason) { case Some(r) => r; case None => "保存失败" }
            LogUtils.error("CheckpointManager", "检查点保存失败: ${reasonStr}")
            return ""
        } catch (e: Exception) {
            LogUtils.error("CheckpointManager", "检查点保存异常: ${e.message}")
            return ""
        }
    }

    /**
     * 加载会话历史（**旧版：不分区**，仅供 lrt / crontab / 持久化处理器使用）。
     *
     * ⚠️ 聊天链路**禁止**调用本方法：它按 `agent_id` 取「最近一条」，
     * 同一 MAIN agent 下所有用户共享同一份历史（2026-11-22 事故 D2 的载体）。
     * 聊天链路必须用带 sessionId / userId 的重载。
     */
    public func loadLatestCheckpoint(agentId: String): Option<Array<Message>> {
        try {
            // T-H1 加固：sort 必须是 Prisma 风格（"-created_at" = 降序）。
            // 原 "created_at DESC" 会被 RequestParserService.parseSort 当成「字段名」，
            // 再由 buildOrderByClause 拼成 `created_at DESC ASC` 非法 SQL，
            // 被 getListWithFilter 的 catch 静默吞掉返回空列表 —— 历史永远读不到。
            let (records, total) = contextsService.getListWithFilter(1, 1, "-created_at", "{\"agent_id\":{\"equals\":\"${agentId}\"}}")
            if (records.isEmpty()) {
                return None
            }
            let po = records[0]
            if (let Some(msgStr) <- po.messages) {
                return Some(deserializeMessages(msgStr))
            }
            return None
        } catch (e: Exception) {
            LogUtils.error("CheckpointManager", "检查点加载异常: ${e.message}")
            return None
        }
    }

    /**
     * 加载会话历史（按 `(agentId, sessionId)` 分区，并校验 creator，REQ-UTC-13）。
     *
     * 读取过滤条件：`agent_id = agentId AND task_id = sessionId`。
     *  - 旧数据的 `task_id` 为 NULL，**永远不会被命中** —— 既不外泄，也不误删；
     *  - `sessionId` 为空 → 直接跳过加载（宁可选错会话，也不加载他人上下文）；
     *  - `creator` 与当前用户不一致 → 拒绝加载（第二道闸口）。
     */
    public func loadLatestCheckpoint(agentId: String, sessionId: String, userId: String): Option<Array<Message>> {
        try {
            if (sessionId.isEmpty()) {
                LogUtils.warn("CheckpointManager", "跳过历史加载：sessionId 为空（不加载任何历史，避免跨会话污染）")
                return None
            }
            if (!isSafePartitionKey(sessionId)) {
                LogUtils.warn("CheckpointManager", "跳过历史加载：sessionId 含非法字符")
                return None
            }
            let filter = "{\"agent_id\":{\"equals\":\"${agentId}\"},\"task_id\":{\"equals\":\"${sessionId}\"}}"
            // T-H1 加固：降序用 Prisma 风格 "-created_at"，勿用 SQL 风格 "created_at DESC"
            // （后者会被拼成 `created_at DESC ASC` 非法 SQL 并被静默吞成空列表）。
            let (records, total) = contextsService.getListWithFilter(1, 1, "-created_at", filter)
            if (records.isEmpty()) {
                return None
            }
            let po = records[0]
            if (!userId.isEmpty()) {
                let creatorVal = po.creator.getOrDefault({ => "" })
                if (!creatorVal.isEmpty() && creatorVal != userId) {
                    LogUtils.warn("CheckpointManager", "拒绝加载会话历史：creator 与当前用户不一致")
                    return None
                }
            }
            if (let Some(msgStr) <- po.messages) {
                return Some(deserializeMessages(msgStr))
            }
            return None
        } catch (e: Exception) {
            LogUtils.error("CheckpointManager", "检查点加载异常: ${e.message}")
            return None
        }
    }

    /**
     * 分区键安全校验：只允许字母 / 数字 / `-` / `_` / `.` / `:`。
     *
     * sessionId 来自客户端，会被拼进过滤条件（最终落到 SQL 的 WHERE 子句），
     * 因此必须先做白名单校验，否则构成注入面。
     * 含非法字符时一律**跳过**（fail-closed），不做「清洗后继续」。
     */
    private func isSafePartitionKey(raw: String): Bool {
        if (raw.isEmpty()) {
            return false
        }
        for (b in raw) {
            let code = Int64(b)
            let isDigit = (code >= 48 && code <= 57)
            let isUpper = (code >= 65 && code <= 90)
            let isLower = (code >= 97 && code <= 122)
            let isSeparator = (code == 45 || code == 95 || code == 46 || code == 58)
            if (!isDigit && !isUpper && !isLower && !isSeparator) {
                return false
            }
        }
        return true
    }

    public func getCheckpointById(contextId: String): Option<AgentContextsPO> {
        try {
            let result = contextsService.getById(contextId)
            if (result.success) {
                if (let Some(data) <- result.data) {
                    return Some<AgentContextsPO>(data)
                }
            }
            return None
        } catch (_: Exception) {
            return None
        }
    }

    public func listCheckpoints(agentId: String, page: Int64, pageSize: Int64): (ArrayList<AgentContextsPO>, Int64) {
        try {
            contextsService.getListWithFilter(Int32(page), Int32(pageSize), "-created_at", "{\"agent_id\":{\"equals\":\"${agentId}\"}}")
        } catch (_: Exception) {
            (ArrayList<AgentContextsPO>(), 0)
        }
    }

    public func deleteCheckpoint(contextId: String): Bool {
        try {
            let result = contextsService.delete(contextId, true)
            return result.success
        } catch (_: Exception) {
            false
        }
    }

    private func serializeMessages(messages: MessageList): String {
        try {
            let arr = JsonArray()
            for (msg in messages) {
                let obj = JsonObject()
                obj.put("role", JsonString(msg.role.toString()))
                obj.put("content", JsonString(msg.content))
                arr.add(obj)
            }
            arr.toString()
        } catch (_: Exception) {
            "[]"
        }
    }

    private func deserializeMessages(jsonStr: String): Array<Message> {
        try {
            let json = JsonValue.fromStr(jsonStr)
            if (!(json is JsonArray)) { return [] }
            let arr = json.asArray()
            let messages = ArrayList<Message>()
            for (i in 0..arr.size()) {
                if (let Some(item) <- arr.get(i)) {
                    if (item is JsonObject) {
                        let obj = item.asObject()
                        var role = MessageRole.User
                        var content = ""
                        if (let Some(r) <- obj.get("role")) {
                            if (r is JsonString) {
                                let roleStr = r.asString().getValue()
                                if (roleStr == "assistant") { role = MessageRole.Assistant }
                                else if (roleStr == "system") { role = MessageRole.System }
                            }
                        }
                        if (let Some(c) <- obj.get("content")) {
                            if (c is JsonString) { content = c.asString().getValue() }
                        }
                        messages.add(Message(role, content))
                    }
                }
            }
            messages.toArray()
        } catch (_: Exception) {
            []
        }
    }
}