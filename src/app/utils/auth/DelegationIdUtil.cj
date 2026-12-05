/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.utils.auth

import f_util.UUID

/**
 * 委托实例 id 派生工具（P1-T12）。
 *
 * 对 design §3.2 的有意偏离（已在工程文档登记）：
 * design 写的是标准 UUIDv5(namespace = agent_def_id, name = user)，但工程内
 * f_util.UUID.sha1(value) 实为「SHA1(value) + version/variant 位重排」，
 * 不接受 namespace；且 UUID.values 为 private，UUID.parse(defId) 后取不到
 * namespace 字节。因此这里用 "defId|userId" 这一确定性输入调 UUID.sha1，
 * 得到 version-5 形状的稳定 UUID。
 *
 * 对 instance_id 而言只需「同 def 同人稳定、不同 def 或人不同、可复现」，
 * 该实现满足 T-12 全部验收；零新增依赖，也不与外部 UUIDv5 生成器互操作。
 */
public class DelegationIdUtil {
    /** 由 agent 定义 id 与人类用户 id 派生稳定的 instance_id */
    public static func deriveInstanceId(defId: String, userId: String): String {
        UUID.sha1("${defId}|${userId}").toString()
    }

    /** 每次签发产生新的委托 id（不用派生值，保证同一用户多次委托可区分） */
    public static func newDelegationId(): String {
        UUID.random().toString()
    }
}
