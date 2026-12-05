/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.tool

/**
 * Agent 能力交集提供者（P3-T28 依赖注入接口）
 *
 * ## 为什么要接口
 *
 * `magic.tool` 包**不得**直接依赖 `magic.app.services.uctoo`
 * ——ToolDispatcher 的既有注释已明确这条约束（「使用依赖注入的
 * PermissionProvider，避免直接依赖 app.services.uctoo」），直接 import
 * 会形成包循环依赖（cjpm 编译期报错，见 test-report §12）。
 *
 * 故与 PermissionProvider 同构：接口声明在 `magic.tool`，
 * 实现在 `magic.app.services.uctoo`（AgentToolPermissionGate），
 * 由组合根装配时注入。
 *
 * ## 语义
 *
 * 判断「以 userId 身份调用 toolName 的动作」是否被允许：
 * 有效权限 = [agent 声明能力 ∩ 人类 RBAC 权限] − DENY_LIST。
 *
 * 实现方负责：解析委托身份（agent_instance 主体）→ 求交 →
 * shadow mode 处理。人类 / agent_service 主体必须直接放行。
 */
public interface AgentCapabilityProvider {
    /**
     * @param userId 人类用户 id
     * @param toolName 工具名
     * @return true = 放行；false = 拒绝
     */
    func checkToolCapability(userId: String, toolName: String): Bool
}
