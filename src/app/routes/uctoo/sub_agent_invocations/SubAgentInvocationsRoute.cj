/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.routes.uctoo.sub_agent_invocations
// ========== 自定义引入区域（在此区域添加自定义import，不会被覆盖）==========
// [T-25][重要] sub_agent_invocations 是派单留痕表，写操作只允许宿主进程（SubAgentTool），禁止人工 CRUD。
// crudgen 重跑会恢复 AutoCreateCode 区内的 add/edit/del/empty-recycle-bin 写路由，
// 重跑后必须回来确认这四条仍处于注释状态（依据 ADR-001 v2 §2.3 / tasks.md T-25）。

// ========== 自动生成代码区域（以下代码会被自动生成覆盖）==========
//#region AutoCreateCode

import magic.app.controllers.uctoo.sub_agent_invocations.SubAgentInvocationsController
import magic.app.core.router.Router

public class SubAgentInvocationsRoute {
    private var router: Router
    private var controller: SubAgentInvocationsController

    public init(router: Router, controller: SubAgentInvocationsController) {
        this.router = router
        this.controller = controller
    }

    public func register(): Router {
        // 先注册自定义路由，避免被动态路由 :id 匹配
        registerCustomRoutes()

        // 按照 uctoo v4 规范，路由路径带 /v1 前缀
        // [T-25] 写入口已关闭：sub_agent_invocations 为派单留痕表，仅允许宿主 SubAgentTool 写入。
        // 下列四条写路由不得放开；crudgen 重跑后若被恢复，须重新注释。
        // router.post("/api/v1/uctoo/sub_agent_invocations/add", controller.add)
        // router.post("/api/v1/uctoo/sub_agent_invocations/edit", controller.edit)
        // router.post("/api/v1/uctoo/sub_agent_invocations/del", controller.delete)

        // 单条查询：必须放在列表查询之前，因为UUID格式与数字不同
        router.get("/api/v1/uctoo/sub_agent_invocations/:id", controller.getSingle)

        // 列表查询：支持 :limit/:page 和 :limit/:page/:skip 两种格式
        router.get("/api/v1/uctoo/sub_agent_invocations/:limit/:page/:skip", controller.getManyWithSkip)
        router.get("/api/v1/uctoo/sub_agent_invocations/:limit/:page", controller.getManyWithPathParams)

        // 导出功能
        router.get("/api/v1/uctoo/sub_agent_invocations/export", controller.export)
        // 清空回收站（写操作，[T-25] 一并关闭）
        // router.post("/api/v1/uctoo/sub_agent_invocations/empty-recycle-bin", controller.emptyRecycleBinSubAgentInvocations)

        return router
    }

//#endregion AutoCreateCode

    /**
     * 注册自定义路由
     * 在此方法中添加定制开发的路由
     */
    public func registerCustomRoutes(): Router {

        return router
    }
}