/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 * 
 * 此文件由 crud-generator 自动生成，请勿手动修改
 * 生成时间：2026-03-24
 * 
 * 路由注册配置
 * 每次使用 crud-generator 生成新的 CRUD 模块时，会自动更新此文件
 */
package magic.app.registry

import magic.app.core.router.Router
import magic.app.routes.uctoo.entity.EntityRoute
import magic.app.routes.uctoo.uctoo_user.UctooUserRoute
import magic.app.routes.uctoo.uctoo_session.UctooSessionRoute
import magic.app.routes.uctoo.user_group.UserGroupRoute
import magic.app.routes.uctoo.permissions.PermissionsRoute
import magic.app.routes.uctoo.user_has_group.UserHasGroupRoute
import magic.app.routes.uctoo.group_has_permission.GroupHasPermissionRoute
import magic.app.routes.uctoo.user_has_account.UserHasAccountRoute
import magic.app.routes.uctoo.uctoo_role.UctooRoleRoute
import magic.app.routes.uctoo.user_has_roles.UserHasRolesRoute
import magic.app.routes.uctoo.role_has_permission.RoleHasPermissionRoute
import magic.app.routes.uctoo.data_access_authorization.DataAccessAuthorizationRoute
import magic.app.routes.uctoo.login_log.LoginLogRoute
import magic.app.routes.uctoo.operate_log.OperateLogRoute
import magic.app.routes.uctoo.db_info.DbInfoRoute
import magic.app.routes.uctoo.application.ApplicationRoute
import magic.app.routes.uctoo.i18.I18Route
import magic.app.routes.uctoo.lang.LangRoute
import magic.app.routes.uctoo.app_access_token.AppAccessTokenRoute
import magic.app.routes.uctoo.agent_skills.AgentSkillsRoute
import magic.app.routes.uctoo.db_connection.DbConnectionRoute
import magic.app.controllers.uctoo.entity.EntityController
import magic.app.controllers.uctoo.uctoo_user.UctooUserController
import magic.app.controllers.uctoo.uctoo_session.UctooSessionController
import magic.app.controllers.uctoo.user_group.UserGroupController
import magic.app.controllers.uctoo.permissions.PermissionsController
import magic.app.controllers.uctoo.user_has_group.UserHasGroupController
import magic.app.controllers.uctoo.group_has_permission.GroupHasPermissionController
import magic.app.controllers.uctoo.user_has_account.UserHasAccountController
import magic.app.controllers.uctoo.uctoo_role.UctooRoleController
import magic.app.controllers.uctoo.user_has_roles.UserHasRolesController
import magic.app.controllers.uctoo.role_has_permission.RoleHasPermissionController
import magic.app.controllers.uctoo.data_access_authorization.DataAccessAuthorizationController
import magic.app.controllers.uctoo.login_log.LoginLogController
import magic.app.controllers.uctoo.operate_log.OperateLogController
import magic.app.controllers.uctoo.db_info.DbInfoController
import magic.app.controllers.uctoo.application.ApplicationController
import magic.app.controllers.uctoo.i18.I18Controller
import magic.app.controllers.uctoo.lang.LangController
import magic.app.controllers.uctoo.app_access_token.AppAccessTokenController
import magic.app.controllers.uctoo.agent_skills.AgentSkillsController

import magic.app.controllers.uctoo.db_connection.DbConnectionController
import magic.app.routes.uctoo.crontab.CrontabRoute
import magic.app.controllers.uctoo.crontab.CrontabController
import magic.app.routes.uctoo.crontab_log.CrontabLogRoute
import magic.app.controllers.uctoo.crontab_log.CrontabLogController
import magic.app.routes.uctoo.crontab_task_registry.CrontabTaskRegistryRoute
import magic.app.controllers.uctoo.crontab_task_registry.CrontabTaskRegistryController

import magic.app.routes.uctoo.agents.AgentsRoute
import magic.app.controllers.uctoo.agents.AgentsController
import magic.app.routes.uctoo.agent_contexts.AgentContextsRoute
import magic.app.controllers.uctoo.agent_contexts.AgentContextsController
import magic.app.routes.uctoo.agent_messages.AgentMessagesRoute
import magic.app.controllers.uctoo.agent_messages.AgentMessagesController
import magic.app.routes.uctoo.agent_tasks.AgentTasksRoute
import magic.app.controllers.uctoo.agent_tasks.AgentTasksController
import magic.app.routes.uctoo.sync_log.SyncLogRoute
import magic.app.controllers.uctoo.sync_log.SyncLogController
import magic.app.routes.uctoo.agent_memories.AgentMemoriesRoute
import magic.app.controllers.uctoo.agent_memories.AgentMemoriesController
import magic.app.routes.uctoo.llm_usage_logs.LlmUsageLogsRoute
import magic.app.controllers.uctoo.llm_usage_logs.LlmUsageLogsController
import magic.app.routes.uctoo.model_pricing.ModelPricingRoute
import magic.app.controllers.uctoo.model_pricing.ModelPricingController
import magic.app.routes.uctoo.llm_channel.LlmChannelRoute
import magic.app.controllers.uctoo.llm_channel.LlmChannelController
import magic.app.routes.uctoo.llm_route_rule.LlmRouteRuleRoute
import magic.app.controllers.uctoo.llm_route_rule.LlmRouteRuleController
import magic.app.routes.uctoo.agent_groups.AgentGroupsRoute
import magic.app.controllers.uctoo.agent_groups.AgentGroupsController
import magic.app.routes.uctoo.agent_executors.AgentExecutorsRoute
import magic.app.controllers.uctoo.agent_executors.AgentExecutorsController
import magic.app.routes.uctoo.agent_approvals.AgentApprovalsRoute
import magic.app.controllers.uctoo.agent_approvals.AgentApprovalsController
import magic.app.routes.uctoo.retrievers.RetrieversRoute
import magic.app.controllers.uctoo.retrievers.RetrieversController
import magic.app.routes.uctoo.usage_quotas.UsageQuotasRoute
import magic.app.controllers.uctoo.usage_quotas.UsageQuotasController
import magic.app.routes.uctoo.event_handlers.EventHandlersRoute
import magic.app.controllers.uctoo.dashboard.AgentDashboardController
import magic.app.controllers.uctoo.llm_usage.{BillingReportController, LlmUsageStatsController}
import magic.app.controllers.uctoo.event_handlers.EventHandlersManagementController
import magic.app.controllers.uctoo.executor.ExecutorSwitchController
import magic.app.controllers.uctoo.skill.SkillValidationController
import magic.app.controllers.uctoo.event_handlers.EventHandlersController
import magic.app.routes.uctoo.attachments.AttachmentsRoute
import magic.app.controllers.uctoo.attachments.AttachmentsController
import magic.app.routes.uctoo.sms_log.SmsLogRoute
import magic.app.controllers.uctoo.sms_log.SmsLogController
import magic.app.routes.uctoo.company.CompanyRoute
import magic.app.controllers.uctoo.company.CompanyController
import magic.app.routes.uctoo.company.PublicCompaniesRoute
import magic.app.controllers.uctoo.company.PublicCompaniesController
import magic.app.routes.uctoo.tasks.TasksRoute
import magic.app.controllers.uctoo.tasks.TasksController
import magic.app.routes.uctoo.tasks.PublicTasksRoute
import magic.app.controllers.uctoo.tasks.PublicTasksController
import magic.app.routes.uctoo.user_has_company.UserHasCompanyRoute
import magic.app.controllers.uctoo.user_has_company.UserHasCompanyController
import magic.app.routes.uctoo.user_has_tasks.UserHasTasksRoute
import magic.app.controllers.uctoo.user_has_tasks.UserHasTasksController
import magic.app.routes.uctoo.messages.MessagesRoute
import magic.app.controllers.uctoo.messages.MessagesController
import magic.app.routes.uctoo.user_score.UserScoreRoute
import magic.app.controllers.uctoo.user_score.UserScoreController
import magic.app.routes.uctoo.task_settlements.TaskSettlementsRoute
import magic.app.controllers.uctoo.task_settlements.TaskSettlementsController
import magic.app.routes.uctoo.point_transactions.PointTransactionsRoute
import magic.app.controllers.uctoo.point_transactions.PointTransactionsController
import magic.app.routes.uctoo.aip_agent_identity.AipAgentIdentityRoute
import magic.app.controllers.uctoo.aip_agent_identity.AipAgentIdentityController
import magic.app.routes.uctoo.aip_agent_credential.AipAgentCredentialRoute
import magic.app.controllers.uctoo.aip_agent_credential.AipAgentCredentialController
import magic.app.routes.uctoo.aip_agent_description.AipAgentDescriptionRoute
import magic.app.controllers.uctoo.aip_agent_description.AipAgentDescriptionController
import magic.app.routes.uctoo.aip_interaction_session.AipInteractionSessionRoute
import magic.app.controllers.uctoo.aip_interaction_session.AipInteractionSessionController
import magic.app.routes.uctoo.aip_interaction_task.AipInteractionTaskRoute
import magic.app.controllers.uctoo.aip_interaction_task.AipInteractionTaskController
import magic.app.routes.uctoo.aip_interaction_message.AipInteractionMessageRoute
import magic.app.controllers.uctoo.aip_interaction_message.AipInteractionMessageController
import magic.app.routes.uctoo.aip_service_config.AipServiceConfigRoute
import magic.app.controllers.uctoo.aip_service_config.AipServiceConfigController
import magic.app.routes.uctoo.aip_discovery_cache.AipDiscoveryCacheRoute
import magic.app.controllers.uctoo.aip_discovery_cache.AipDiscoveryCacheController
import magic.app.routes.uctoo.config.ConfigRoute
import magic.app.controllers.uctoo.config.ConfigController
import magic.app.routes.uctoo.orchestration_plans.OrchestrationPlansRoute
import magic.app.controllers.uctoo.orchestration_plans.OrchestrationPlansController
import magic.app.routes.uctoo.orchestration_steps.OrchestrationStepsRoute
import magic.app.controllers.uctoo.orchestration_steps.OrchestrationStepsController
import magic.app.routes.uctoo.execution_evidences.ExecutionEvidencesRoute
import magic.app.controllers.uctoo.execution_evidences.ExecutionEvidencesController
import magic.app.routes.uctoo.verification_evidences.VerificationEvidencesRoute
import magic.app.controllers.uctoo.verification_evidences.VerificationEvidencesController
import magic.app.routes.uctoo.skill_compositions.SkillCompositionsRoute
import magic.app.controllers.uctoo.skill_compositions.SkillCompositionsController
import magic.app.routes.uctoo.composition_executions.CompositionExecutionsRoute
import magic.app.controllers.uctoo.composition_executions.CompositionExecutionsController
import magic.app.routes.uctoo.agent_group_members.AgentGroupMembersRoute
import magic.app.controllers.uctoo.agent_group_members.AgentGroupMembersController
import magic.app.routes.uctoo.agent_verification_records.AgentVerificationRecordsRoute
import magic.app.controllers.uctoo.agent_verification_records.AgentVerificationRecordsController
import magic.app.routes.uctoo.agent_loop_metrics.AgentLoopMetricsRoute
import magic.app.controllers.uctoo.agent_loop_metrics.AgentLoopMetricsController
import magic.app.routes.uctoo.agent_loop_tuning_configs.AgentLoopTuningConfigsRoute
import magic.app.controllers.uctoo.agent_loop_tuning_configs.AgentLoopTuningConfigsController
import magic.app.routes.uctoo.skill_usage_stats.SkillUsageStatsRoute
import magic.app.controllers.uctoo.skill_usage_stats.SkillUsageStatsController
import magic.app.routes.uctoo.agent_kanban_tasks.AgentKanbanTasksRoute
import magic.app.controllers.uctoo.agent_kanban_tasks.AgentKanbanTasksController
import magic.app.routes.uctoo.long_running_task_artifact.LongRunningTaskArtifactRoute
import magic.app.controllers.uctoo.long_running_task_artifact.LongRunningTaskArtifactController
import magic.app.routes.uctoo.long_running_task.LongRunningTaskRoute
import magic.app.controllers.uctoo.long_running_task.LongRunningTaskController
import magic.app.routes.uctoo.long_running_task_evolution.LongRunningTaskEvolutionRoute
import magic.app.controllers.uctoo.long_running_task_evolution.LongRunningTaskEvolutionController
import magic.app.routes.uctoo.lrt_verify_job.LrtVerifyJobRoute
import magic.app.controllers.uctoo.lrt_verify_job.LrtVerifyJobController
// SDD 两张表路由注册（恢复 crudgen 自动生成状态，2026-09-30）：sdd_projects / sub_agent_invocations
import magic.app.routes.uctoo.sdd_projects.SddProjectsRoute
import magic.app.controllers.uctoo.sdd_projects.SddProjectsController
import magic.app.routes.uctoo.sub_agent_invocations.SubAgentInvocationsRoute
import magic.app.controllers.uctoo.sub_agent_invocations.SubAgentInvocationsController
// SDD 编排薄路由（T-09）：语义入口，非通用 CRUD，单独注册
import magic.app.routes.uctoo.sdd.SddOrchestrationRoute
import magic.app.controllers.uctoo.sdd.SddOrchestrationController
import magic.app.routes.uctoo.llm_channel_audit.LlmChannelAuditRoute
import magic.app.controllers.uctoo.llm_channel_audit.LlmChannelAuditController
import magic.app.routes.uctoo.llm_channel_health.LlmChannelHealthRoute
import magic.app.controllers.uctoo.llm_channel_health.LlmChannelHealthController
import magic.app.routes.uctoo.llm_channel_model.LlmChannelModelRoute
import magic.app.controllers.uctoo.llm_channel_model.LlmChannelModelController
import magic.app.routes.uctoo.agent_instance.AgentInstanceRoute
import magic.app.controllers.uctoo.agent_instance.AgentInstanceController
import magic.app.services.uctoo.{
    EntityService,
    UctooUserService,
    UctooSessionService,
    UserGroupService,
    PermissionsService,
    UserHasGroupService,
    GroupHasPermissionService,
    UserHasAccountService,
    UctooRoleService,
    UserHasRolesService,
    RoleHasPermissionService,
    DataAccessAuthorizationService,
    LoginLogService,
    OperateLogService,
    DbInfoService,
    ApplicationService,
    I18Service,
    LangService,
    AppAccessTokenService,
    AgentSkillsService,
    DbConnectionService,
    CrontabService,
    CrontabLogService,

    CrontabTaskRegistryService,

    AgentsService,
    AgentContextsService,
    AgentMessagesService,
    AgentTasksService,
    SyncLogService,
    AgentMemoriesService,
    LlmUsageLogsService,
    ModelPricingService,
    AgentGroupsService,
    AgentExecutorsService,
    AgentApprovalsService,
    RetrieversService,
    UsageQuotasService,
    EventHandlersService,
    AttachmentsService,
    SmsLogService,
    CompanyService,
    UserHasCompanyService,
    UserHasTasksService,
    MessagesService,
    TasksService,

    UserScoreService,
    TaskSettlementsService,
    PointTransactionsService,
    AipAgentIdentityService,
    AipAgentCredentialService,
    AipAgentDescriptionService,
    AipInteractionSessionService,
    AipInteractionTaskService,
    AipInteractionMessageService,
    AipServiceConfigService,
    AipDiscoveryCacheService,
    ConfigService,
    OrchestrationPlansService,
    OrchestrationStepsService,
    ExecutionEvidencesService,
    VerificationEvidencesService,
    SkillCompositionsService,
    CompositionExecutionsService,
    AgentGroupMembersService,
    AgentVerificationRecordsService,
    AgentLoopMetricsService,
    AgentLoopTuningConfigsService,
    SkillUsageStatsService,
    AgentKanbanTasksService,
    LongRunningTaskArtifactService,
    LongRunningTaskEvolutionService,
    LrtVerifyJobService,
    SddProjectsService,
    SubAgentInvocationsService,
    LlmChannelAuditService,
    LlmChannelHealthService,
    LlmChannelModelService,
    LlmChannelService,
    LlmRouteRuleService,
    AgentInstanceService,}
import magic.app.services.crontab.SchedulerService


/**
 * AutoRouteConfig - 自动路由配置
 * 
 * 此类提供所有 CRUD 路由的自动注册配置
 * 由 crud-generator 自动维护
 */
public class AutoRouteConfig {
    
    /**
     * 初始化路由注册表
     * @param registry 路由注册表
     */
    public static func initRegistry(registry: RouteRegistry): Unit {
        
        // DbInfo 路由
        registry.add(RouteEntry(
            "db_info",
            "/api/v1/uctoo/db_info",
            10,
            true,
            { router: Router =>
                let service = DbInfoService()
                let controller = DbInfoController(service)
                let route = DbInfoRoute(router, controller)
                route.register()
            }
        ))
        
        // Entity 路由
   /*     registry.add(RouteEntry(
            "entity",
            "/api/v1/uctoo/entity",
            10,
            true,
            { router: Router =>
                let service = EntityService()
                let controller = EntityController(service)
                let route = EntityRoute(router, controller)
                route.register()
            }
        ))*/
        
        // OperateLog 路由
        registry.add(RouteEntry(
            "operate_log",
            "/api/v1/uctoo/operate_log",
            10,
            true,
            { router: Router =>
                let service = OperateLogService()
                let controller = OperateLogController(service)
                let route = OperateLogRoute(router, controller)
                route.register()
            }
        ))
        
        // LoginLog 路由
        registry.add(RouteEntry(
            "login_log",
            "/api/v1/uctoo/login_log",
            10,
            true,
            { router: Router =>
                let service = LoginLogService()
                let controller = LoginLogController(service)
                let route = LoginLogRoute(router, controller)
                route.register()
            }
        ))

        // CrontabTaskRegistry 路由
        registry.add(RouteEntry(
            "crontab_task_registry",
            "/api/v1/uctoo/crontab_task_registry",
            10,
            true,
            { router: Router =>
                let service = CrontabTaskRegistryService()
                let controller = CrontabTaskRegistryController(service)
                let route = CrontabTaskRegistryRoute(router, controller)
                route.register()
            }
        ))

        // CrontabLog 路由
        registry.add(RouteEntry(
            "crontab_log",
            "/api/v1/uctoo/crontab_log",
            10,
            true,
            { router: Router =>
                let service = CrontabLogService()
                let controller = CrontabLogController(service)
                let route = CrontabLogRoute(router, controller)
                route.register()
            }
        ))

        // Crontab 路由
        registry.add(RouteEntry(
            "crontab",
            "/api/v1/uctoo/crontab",
            10,
            true,
            { router: Router =>
                let service = CrontabService()
                let schedulerService = SchedulerService()
                let logService = CrontabLogService()
                let controller = CrontabController(service, schedulerService, logService)
                let route = CrontabRoute(router, controller)
                route.register()
            }
        ))

        // DbConnection 路由
        registry.add(RouteEntry(
            "db_connection",
            "/api/v1/uctoo/db_connection",
            10,
            true,
            { router: Router =>
                let service = DbConnectionService()
                let controller = DbConnectionController(service)
                let route = DbConnectionRoute(router, controller)
                route.register()
            }
        ))

        
        // 1. UctooUser 路由
        registry.add(RouteEntry(
            "uctoo_user",
            "/api/v1/uctoo/uctoo_user",
            20,
            true,
            { router: Router =>
                let service = UctooUserService()
                let userHasRolesService = UserHasRolesService()
                let controller = UctooUserController(service, userHasRolesService)
                let route = UctooUserRoute(router, controller)
                route.register()
            }
        ))
        
        // 3. UctooSession 路由
        registry.add(RouteEntry(
            "uctoo_session",
            "/api/v1/uctoo/uctoo_session",
            30,
            true,
            { router: Router =>
                let service = UctooSessionService()
                let controller = UctooSessionController(service)
                let route = UctooSessionRoute(router, controller)
                route.register()
            }
        ))
        
        // 4. UserGroup 路由
        registry.add(RouteEntry(
            "user_group",
            "/api/v1/uctoo/user_group",
            40,
            true,
            { router: Router =>
                let service = UserGroupService()
                let controller = UserGroupController(service)
                let route = UserGroupRoute(router, controller)
                route.register()
            }
        ))
        
        // 5. Permissions 路由
        registry.add(RouteEntry(
            "permissions",
            "/api/v1/uctoo/permissions",
            50,
            true,
            { router: Router =>
                let service = PermissionsService()
                let controller = PermissionsController(service)
                let route = PermissionsRoute(router, controller)
                route.register()
            }
        ))
        
        // 6. UserHasGroup 路由 (复合主键)
        registry.add(RouteEntry(
            "user_has_group",
            "/api/v1/uctoo/user_has_group",
            60,
            true,
            { router: Router =>
                let service = UserHasGroupService()
                let controller = UserHasGroupController(service)
                let route = UserHasGroupRoute(router, controller)
                route.register()
            }
        ))
        
        // 7. GroupHasPermission 路由 (复合主键)
        registry.add(RouteEntry(
            "group_has_permission",
            "/api/v1/uctoo/group_has_permission",
            70,
            true,
            { router: Router =>
                let service = GroupHasPermissionService()
                let controller = GroupHasPermissionController(service)
                let route = GroupHasPermissionRoute(router, controller)
                route.register()
            }
        ))
        
        // 8. UserHasAccount 路由
        registry.add(RouteEntry(
            "user_has_account",
            "/api/v1/uctoo/user_has_account",
            80,
            true,
            { router: Router =>
                let service = UserHasAccountService()
                let controller = UserHasAccountController(service)
                let route = UserHasAccountRoute(router, controller)
                route.register()
            }
        ))
        
        // ==================== V4 权限体系路由配置 ====================
        
        // 9. UctooRole 路由 (角色表)
        registry.add(RouteEntry(
            "uctoo_role",
            "/api/v1/uctoo/uctoo_role",
            90,
            true,
            { router: Router =>
                let service = UctooRoleService()
                let controller = UctooRoleController(service)
                let route = UctooRoleRoute(router, controller)
                route.register()
            }
        ))
        
        // 10. UserHasRoles 路由 (用户-角色关联表)
        registry.add(RouteEntry(
            "user_has_roles",
            "/api/v1/uctoo/user_has_roles",
            100,
            true,
            { router: Router =>
                let service = UserHasRolesService()
                let controller = UserHasRolesController(service)
                let route = UserHasRolesRoute(router, controller)
                route.register()
            }
        ))
        
        // 11. RoleHasPermission 路由 (角色-权限关联表, 复合主键)
        registry.add(RouteEntry(
            "role_has_permission",
            "/api/v1/uctoo/role_has_permission",
            110,
            true,
            { router: Router =>
                let service = RoleHasPermissionService()
                let controller = RoleHasPermissionController(service)
                let route = RoleHasPermissionRoute(router, controller)
                route.register()
            }
        ))
        
        // 12. DataAccessAuthorization 路由 (行级数据权限表)
        registry.add(RouteEntry(
            "data_access_authorization",
            "/api/v1/uctoo/data_access_authorization",
            120,
            true,
            { router: Router =>
                let service = DataAccessAuthorizationService()
                let controller = DataAccessAuthorizationController(service)
                let route = DataAccessAuthorizationRoute(router, controller)
                route.register()
            }
        ))
        
        // 13. Application 路由 (应用管理)
        registry.add(RouteEntry(
            "application",
            "/api/v1/uctoo/application",
            160,
            true,
            { router: Router =>
                let service = ApplicationService()
                let controller = ApplicationController(service)
                let route = ApplicationRoute(router, controller)
                route.register()
            }
        ))
        
        // 14. I18 路由 (国际化内容)
        registry.add(RouteEntry(
            "i18",
            "/api/v1/uctoo/i18",
            170,
            true,
            { router: Router =>
                let service = I18Service()
                let controller = I18Controller(service)
                let route = I18Route(router, controller)
                route.register()
            }
        ))
        
        // 15. Lang 路由 (语言管理)
        registry.add(RouteEntry(
            "lang",
            "/api/v1/uctoo/lang",
            180,
            true,
            { router: Router =>
                let service = LangService()
                let controller = LangController(service)
                let route = LangRoute(router, controller)
                route.register()
            }
        ))
        
        // 16. AppAccessToken 路由 (应用access_token)
        registry.add(RouteEntry(
            "app_access_token",
            "/api/v1/uctoo/app_access_token",
            190,
            true,
            { router: Router =>
                let service = AppAccessTokenService()
                let controller = AppAccessTokenController(service)
                let route = AppAccessTokenRoute(router, controller)
                route.register()
            }
        ))
        
        // 17. AgentSkills 路由 (Agent技能管理)
        registry.add(RouteEntry(
            "agent_skills",
            "/api/v1/uctoo/agent_skills",
            200,
            true,
            { router: Router =>
                let service = AgentSkillsService()
                let controller = AgentSkillsController(service)
                let route = AgentSkillsRoute(router, controller)
                route.register()
            }
        ))
        
        // ==================== CRUD 路由配置 ====================
        // AgentInstance 路由
        registry.add(RouteEntry(
            "agent_instance",
            "/api/v1/uctoo/agent_instance",
            10,
            true,
            { router: Router =>
                let service = AgentInstanceService()
                let controller = AgentInstanceController(service)
                let route = AgentInstanceRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // LlmChannelModel 路由
        registry.add(RouteEntry(
            "llm_channel_model",
            "/api/v1/uctoo/llm_channel_model",
            10,
            true,
            { router: Router =>
                let service = LlmChannelModelService()
                let controller = LlmChannelModelController(service)
                let route = LlmChannelModelRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // LlmChannelHealth 路由
        registry.add(RouteEntry(
            "llm_channel_health",
            "/api/v1/uctoo/llm_channel_health",
            10,
            true,
            { router: Router =>
                let service = LlmChannelHealthService()
                let controller = LlmChannelHealthController(service)
                let route = LlmChannelHealthRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // LlmChannelAudit 路由
        registry.add(RouteEntry(
            "llm_channel_audit",
            "/api/v1/uctoo/llm_channel_audit",
            10,
            true,
            { router: Router =>
                let service = LlmChannelAuditService()
                let controller = LlmChannelAuditController(service)
                let route = LlmChannelAuditRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // SubAgentInvocations 路由（恢复 crudgen 自动生成状态，2026-09-30）
        registry.add(RouteEntry(
            "sub_agent_invocations",
            "/api/v1/uctoo/sub_agent_invocations",
            10,
            true,
            { router: Router =>
                let service = SubAgentInvocationsService()
                let controller = SubAgentInvocationsController(service)
                let route = SubAgentInvocationsRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // SddProjects 路由（恢复 crudgen 自动生成状态，2026-09-30）
        registry.add(RouteEntry(
            "sdd_projects",
            "/api/v1/uctoo/sdd_projects",
            10,
            true,
            { router: Router =>
                let service = SddProjectsService()
                let controller = SddProjectsController(service)
                let route = SddProjectsRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // SDD 编排薄路由（T-09）：真派生落在宿主侧，这里只暴露 start / run-stage / status
        // 三个语义入口（sdd_projects / sub_agent_invocations 的通用 CRUD 已于 2026-09-30 恢复注册）。
        registry.add(RouteEntry(
            "sdd_orchestration",
            "/api/v1/uctoo/sdd",
            10,
            true,
            { router: Router =>
                let controller = SddOrchestrationController()
                let route = SddOrchestrationRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // LrtVerifyJob 路由
        registry.add(RouteEntry(
            "lrt_verify_job",
            "/api/v1/uctoo/lrt_verify_job",
            10,
            true,
            { router: Router =>
                let service = LrtVerifyJobService()
                let controller = LrtVerifyJobController(service)
                let route = LrtVerifyJobRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // LongRunningTaskEvolution 路由
        registry.add(RouteEntry(
            "long_running_task_evolution",
            "/api/v1/uctoo/long_running_task_evolution",
            10,
            true,
            { router: Router =>
                let service = LongRunningTaskEvolutionService()
                let controller = LongRunningTaskEvolutionController(service)
                let route = LongRunningTaskEvolutionRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // LongRunningTaskArtifact 路由
        registry.add(RouteEntry(
            "long_running_task_artifact",
            "/api/v1/uctoo/long_running_task_artifact",
            10,
            true,
            { router: Router =>
                let service = LongRunningTaskArtifactService()
                let controller = LongRunningTaskArtifactController(service)
                let route = LongRunningTaskArtifactRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // LongRunningTask 路由 (spec §9.1：7 个用户 API + trace)
        registry.add(RouteEntry(
            "long_running_task",
            "/api/v1/uctoo/long_running_task",
            10,
            true,
            { router: Router =>
                let controller = LongRunningTaskController()
                let route = LongRunningTaskRoute(router, controller)
                route.register()
                route.registerCustomRoutes()
            }
        ))

        // AgentKanbanTasks 路由
        registry.add(RouteEntry(
            "agent_kanban_tasks",
            "/api/v1/uctoo/agent_kanban_tasks",
            10,
            true,
            { router: Router =>
                let service = AgentKanbanTasksService()
                let controller = AgentKanbanTasksController(service)
                let route = AgentKanbanTasksRoute(router, controller)
                route.register()
            }
        ))

        // SkillUsageStats 路由
        registry.add(RouteEntry(
            "skill_usage_stats",
            "/api/v1/uctoo/skill_usage_stats",
            10,
            true,
            { router: Router =>
                let service = SkillUsageStatsService()
                let controller = SkillUsageStatsController(service)
                let route = SkillUsageStatsRoute(router, controller)
                route.register()
            }
        ))

        // AgentLoopTuningConfigs 路由
        registry.add(RouteEntry(
            "agent_loop_tuning_configs",
            "/api/v1/uctoo/agent_loop_tuning_configs",
            10,
            true,
            { router: Router =>
                let service = AgentLoopTuningConfigsService()
                let controller = AgentLoopTuningConfigsController(service)
                let route = AgentLoopTuningConfigsRoute(router, controller)
                route.register()
            }
        ))

        // AgentLoopMetrics 路由
        registry.add(RouteEntry(
            "agent_loop_metrics",
            "/api/v1/uctoo/agent_loop_metrics",
            10,
            true,
            { router: Router =>
                let service = AgentLoopMetricsService()
                let controller = AgentLoopMetricsController(service)
                let route = AgentLoopMetricsRoute(router, controller)
                route.register()
            }
        ))

        // AgentVerificationRecords 路由
        registry.add(RouteEntry(
            "agent_verification_records",
            "/api/v1/uctoo/agent_verification_records",
            10,
            true,
            { router: Router =>
                let service = AgentVerificationRecordsService()
                let controller = AgentVerificationRecordsController(service)
                let route = AgentVerificationRecordsRoute(router, controller)
                route.register()
            }
        ))

        // AgentGroupMembers 路由
        registry.add(RouteEntry(
            "agent_group_members",
            "/api/v1/uctoo/agent_group_members",
            10,
            true,
            { router: Router =>
                let service = AgentGroupMembersService()
                let controller = AgentGroupMembersController(service)
                let route = AgentGroupMembersRoute(router, controller)
                route.register()
            }
        ))


        // CompositionExecutions 路由
        registry.add(RouteEntry(
            "composition_executions",
            "/api/v1/uctoo/composition_executions",
            10,
            true,
            { router: Router =>
                let service = CompositionExecutionsService()
                let controller = CompositionExecutionsController(service)
                let route = CompositionExecutionsRoute(router, controller)
                route.register()
            }
        ))

        // SkillCompositions 路由
        registry.add(RouteEntry(
            "skill_compositions",
            "/api/v1/uctoo/skill_compositions",
            10,
            true,
            { router: Router =>
                let service = SkillCompositionsService()
                let controller = SkillCompositionsController(service)
                let route = SkillCompositionsRoute(router, controller)
                route.register()
            }
        ))

        // VerificationEvidences 路由
        registry.add(RouteEntry(
            "verification_evidences",
            "/api/v1/uctoo/verification_evidences",
            10,
            true,
            { router: Router =>
                let service = VerificationEvidencesService()
                let controller = VerificationEvidencesController(service)
                let route = VerificationEvidencesRoute(router, controller)
                route.register()
            }
        ))

        // ExecutionEvidences 路由
        registry.add(RouteEntry(
            "execution_evidences",
            "/api/v1/uctoo/execution_evidences",
            10,
            true,
            { router: Router =>
                let service = ExecutionEvidencesService()
                let controller = ExecutionEvidencesController(service)
                let route = ExecutionEvidencesRoute(router, controller)
                route.register()
            }
        ))

        // OrchestrationSteps 路由
        registry.add(RouteEntry(
            "orchestration_steps",
            "/api/v1/uctoo/orchestration_steps",
            10,
            true,
            { router: Router =>
                let service = OrchestrationStepsService()
                let controller = OrchestrationStepsController(service)
                let route = OrchestrationStepsRoute(router, controller)
                route.register()
            }
        ))

        // OrchestrationPlans 路由
        registry.add(RouteEntry(
            "orchestration_plans",
            "/api/v1/uctoo/orchestration_plans",
            10,
            true,
            { router: Router =>
                let service = OrchestrationPlansService()
                let controller = OrchestrationPlansController(service)
                let route = OrchestrationPlansRoute(router, controller)
                route.register()
            }
        ))


        // Config 路由
        registry.add(RouteEntry(
            "config",
            "/api/v1/uctoo/config",
            10,
            true,
            { router: Router =>
                let service = ConfigService()
                let controller = ConfigController(service)
                let route = ConfigRoute(router, controller)
                route.register()
            }
        ))

        // AipDiscoveryCache 路由
        registry.add(RouteEntry(
            "aip_discovery_cache",
            "/api/v1/uctoo/aip_discovery_cache",
            10,
            true,
            { router: Router =>
                let service = AipDiscoveryCacheService()
                let controller = AipDiscoveryCacheController(service)
                let route = AipDiscoveryCacheRoute(router, controller)
                route.register()
            }
        ))

        // AipServiceConfig 路由
        registry.add(RouteEntry(
            "aip_service_config",
            "/api/v1/uctoo/aip_service_config",
            10,
            true,
            { router: Router =>
                let service = AipServiceConfigService()
                let controller = AipServiceConfigController(service)
                let route = AipServiceConfigRoute(router, controller)
                route.register()
            }
        ))

        // AipInteractionMessage 路由
        registry.add(RouteEntry(
            "aip_interaction_message",
            "/api/v1/uctoo/aip_interaction_message",
            10,
            true,
            { router: Router =>
                let service = AipInteractionMessageService()
                let controller = AipInteractionMessageController(service)
                let route = AipInteractionMessageRoute(router, controller)
                route.register()
            }
        ))

        // AipInteractionTask 路由
        registry.add(RouteEntry(
            "aip_interaction_task",
            "/api/v1/uctoo/aip_interaction_task",
            10,
            true,
            { router: Router =>
                let service = AipInteractionTaskService()
                let controller = AipInteractionTaskController(service)
                let route = AipInteractionTaskRoute(router, controller)
                route.register()
            }
        ))

        // AipInteractionSession 路由
        registry.add(RouteEntry(
            "aip_interaction_session",
            "/api/v1/uctoo/aip_interaction_session",
            10,
            true,
            { router: Router =>
                let service = AipInteractionSessionService()
                let controller = AipInteractionSessionController(service)
                let route = AipInteractionSessionRoute(router, controller)
                route.register()
            }
        ))

        // AipAgentDescription 路由
        registry.add(RouteEntry(
            "aip_agent_description",
            "/api/v1/uctoo/aip_agent_description",
            10,
            true,
            { router: Router =>
                let service = AipAgentDescriptionService()
                let controller = AipAgentDescriptionController(service)
                let route = AipAgentDescriptionRoute(router, controller)
                route.register()
            }
        ))

        // AipAgentCredential 路由
        registry.add(RouteEntry(
            "aip_agent_credential",
            "/api/v1/uctoo/aip_agent_credential",
            10,
            true,
            { router: Router =>
                let service = AipAgentCredentialService()
                let controller = AipAgentCredentialController(service)
                let route = AipAgentCredentialRoute(router, controller)
                route.register()
            }
        ))

        // AipAgentIdentity 路由
        registry.add(RouteEntry(
            "aip_agent_identity",
            "/api/v1/uctoo/aip_agent_identity",
            10,
            true,
            { router: Router =>
                let service = AipAgentIdentityService()
                let controller = AipAgentIdentityController(service)
                let route = AipAgentIdentityRoute(router, controller)
                route.register()
            }
        ))

        // PointTransactions 路由
        registry.add(RouteEntry(
            "point_transactions",
            "/api/v1/uctoo/point_transactions",
            10,
            true,
            { router: Router =>
                let service = PointTransactionsService()
                let controller = PointTransactionsController(service)
                let route = PointTransactionsRoute(router, controller)
                route.register()
            }
        ))

        // TaskSettlements 路由
        registry.add(RouteEntry(
            "task_settlements",
            "/api/v1/uctoo/task_settlements",
            10,
            true,
            { router: Router =>
                let service = TaskSettlementsService()
                let controller = TaskSettlementsController(service)
                let route = TaskSettlementsRoute(router, controller)
                route.register()
            }
        ))

        // UserScore 路由
        registry.add(RouteEntry(
            "user_score",
            "/api/v1/uctoo/user_score",
            10,
            true,
            { router: Router =>
                let service = UserScoreService()
                let controller = UserScoreController(service)
                let route = UserScoreRoute(router, controller)
                route.register()
            }
        ))

        // Messages 路由
        registry.add(RouteEntry(
            "messages",
            "/api/v1/uctoo/messages",
            10,
            true,
            { router: Router =>
                let service = MessagesService()
                let controller = MessagesController(service)
                let route = MessagesRoute(router, controller)
                route.register()
            }
        ))

        // UserHasTasks 路由
        registry.add(RouteEntry(
            "user_has_tasks",
            "/api/v1/uctoo/user_has_tasks",
            10,
            true,
            { router: Router =>
                let service = UserHasTasksService()
                let controller = UserHasTasksController(service)
                let route = UserHasTasksRoute(router, controller)
                route.register()
            }
        ))

        // UserHasCompany 路由
        registry.add(RouteEntry(
            "user_has_company",
            "/api/v1/uctoo/user_has_company",
            10,
            true,
            { router: Router =>
                let service = UserHasCompanyService()
                let controller = UserHasCompanyController(service)
                let route = UserHasCompanyRoute(router, controller)
                route.register()
            }
        ))

        // Tasks 路由
        registry.add(RouteEntry(
            "tasks",
            "/api/v1/uctoo/tasks",
            10,
            true,
            { router: Router =>
                let service = TasksService()
                let controller = TasksController(service)
                let route = TasksRoute(router, controller)
                route.register()
            }
        ))

        // Company 路由
        registry.add(RouteEntry(
            "company",
            "/api/v1/uctoo/company",
            10,
            true,
            { router: Router =>
                let service = CompanyService()
                let controller = CompanyController(service)
                let route = CompanyRoute(router, controller)
                route.register()
            }
        ))

        // SmsLog 路由
        registry.add(RouteEntry(
            "sms_log",
            "/api/v1/uctoo/sms_log",
            10,
            true,
            { router: Router =>
                let service = SmsLogService()
                let controller = SmsLogController(service)
                let route = SmsLogRoute(router, controller)
                route.register()
            }
        ))

        // Attachments 路由
        registry.add(RouteEntry(
            "attachments",
            "/api/v1/uctoo/attachments",
            10,
            true,
            { router: Router =>
                let service = AttachmentsService()
                let controller = AttachmentsController(service)
                let route = AttachmentsRoute(router, controller)
                route.register()
            }
        ))

        // EventHandlers 路由
        registry.add(RouteEntry(
            "event_handlers",
            "/api/v1/uctoo/event_handlers",
            10,
            true,
            { router: Router =>
                let service = EventHandlersService()
                let controller = EventHandlersController(service)
                let route = EventHandlersRoute(router, controller)
                route.register()
            }
        ))

        // UsageQuotas 路由
        registry.add(RouteEntry(
            "usage_quotas",
            "/api/v1/uctoo/usage_quotas",
            10,
            true,
            { router: Router =>
                let service = UsageQuotasService()
                let controller = UsageQuotasController(service)
                let route = UsageQuotasRoute(router, controller)
                route.register()
            }
        ))

        // Retrievers 路由
        registry.add(RouteEntry(
            "retrievers",
            "/api/v1/uctoo/retrievers",
            10,
            true,
            { router: Router =>
                let service = RetrieversService()
                let controller = RetrieversController(service)
                let route = RetrieversRoute(router, controller)
                route.register()
            }
        ))

        // AgentApprovals 路由
        registry.add(RouteEntry(
            "agent_approvals",
            "/api/v1/uctoo/agent_approvals",
            10,
            true,
            { router: Router =>
                let service = AgentApprovalsService()
                let controller = AgentApprovalsController(service)
                let route = AgentApprovalsRoute(router, controller)
                route.register()
            }
        ))

        // AgentExecutors 路由
        registry.add(RouteEntry(
            "agent_executors",
            "/api/v1/uctoo/agent_executors",
            10,
            true,
            { router: Router =>
                let service = AgentExecutorsService()
                let controller = AgentExecutorsController(service)
                let route = AgentExecutorsRoute(router, controller)
                route.register()
            }
        ))

        // AgentGroups 路由
        registry.add(RouteEntry(
            "agent_groups",
            "/api/v1/uctoo/agent_groups",
            10,
            true,
            { router: Router =>
                let service = AgentGroupsService()
                let controller = AgentGroupsController(service)
                let route = AgentGroupsRoute(router, controller)
                route.register()
            }
        ))

        // ModelPricing 路由
        registry.add(RouteEntry(
            "model_pricing",
            "/api/v1/uctoo/model_pricing",
            10,
            true,
            { router: Router =>
                let service = ModelPricingService()
                let controller = ModelPricingController(service)
                let route = ModelPricingRoute(router, controller)
                route.register()
            }
        ))

        // LlmChannel 路由（T012：通道管理 API — list/detail/add/edit/del/toggle/default/test/reload）
        registry.add(RouteEntry(
            "llm_channel",
            "/api/v1/uctoo/llm_channel",
            10,
            true,
            { router: Router =>
                let controller = LlmChannelController(LlmChannelService())
                let route = LlmChannelRoute(router, controller)
                route.register()
            }
        ))

        // LlmRouteRule 路由（T027：通道路由规则 list/add/edit/del/evaluate）
        registry.add(RouteEntry(
            "llm_route_rule",
            "/api/v1/uctoo/llm_route_rule",
            10,
            true,
            { router: Router =>
                let controller = LlmRouteRuleController(LlmRouteRuleService())
                let route = LlmRouteRuleRoute(router, controller)
                route.register()
            }
        ))

        // LlmUsageLogs 路由
        registry.add(RouteEntry(
            "llm_usage_logs",
            "/api/v1/uctoo/llm_usage_logs",
            10,
            true,
            { router: Router =>
                let service = LlmUsageLogsService()
                let controller = LlmUsageLogsController(service)
                let route = LlmUsageLogsRoute(router, controller)
                route.register()
            }
        ))

        // AgentMemories 路由
        registry.add(RouteEntry(
            "agent_memories",
            "/api/v1/uctoo/agent_memories",
            10,
            true,
            { router: Router =>
                let service = AgentMemoriesService()
                let controller = AgentMemoriesController(service)
                let route = AgentMemoriesRoute(router, controller)
                route.register()
            }
        ))

        // SyncLog 路由
        registry.add(RouteEntry(
            "sync_log",
            "/api/v1/uctoo/sync_log",
            10,
            true,
            { router: Router =>
                let service = SyncLogService()
                let controller = SyncLogController(service)
                let route = SyncLogRoute(router, controller)
                route.register()
            }
        ))

        
        // Agents 路由 (Agent管理)
        registry.add(RouteEntry(
            "agents",
            "/api/v1/uctoo/agents",
            210,
            true,
            { router: Router =>
                let service = AgentsService()
                let controller = AgentsController(service)
                let route = AgentsRoute(router, controller)
                route.register()
            }
        ))
        
        // AgentContexts 路由 (Agent上下文)
        registry.add(RouteEntry(
            "agent_contexts",
            "/api/v1/uctoo/agent_contexts",
            220,
            true,
            { router: Router =>
                let service = AgentContextsService()
                let controller = AgentContextsController(service)
                let route = AgentContextsRoute(router, controller)
                route.register()
            }
        ))
        
        // AgentMessages 路由 (Agent消息)
        registry.add(RouteEntry(
            "agent_messages",
            "/api/v1/uctoo/agent_messages",
            230,
            true,
            { router: Router =>
                let service = AgentMessagesService()
                let controller = AgentMessagesController(service)
                let route = AgentMessagesRoute(router, controller)
                route.register()
            }
        ))
        
        // AgentTasks 路由 (Agent任务)
        registry.add(RouteEntry(
            "agent_tasks",
            "/api/v1/uctoo/agent_tasks",
            240,
            true,
            { router: Router =>
                let service = AgentTasksService()
                let controller = AgentTasksController(service)
                let route = AgentTasksRoute(router, controller)
                route.register()
            }
        ))

        // AgentDashboard 路由 (Agent监控仪表板)
        registry.add(RouteEntry(
            "agent_dashboard",
            "/api/v1/uctoo/agent-dashboard",
            250,
            true,
            { router: Router =>
                let controller = AgentDashboardController()
                router.get("/api/v1/uctoo/agent-dashboard/overview", controller.overview)
                router.get("/api/v1/uctoo/agent-dashboard/agent-type-distribution", controller.agentTypeDistribution)
                router.get("/api/v1/uctoo/agent-dashboard/task-status-distribution", controller.taskStatusDistribution)
                router.get("/api/v1/uctoo/agent-dashboard/memory-stats", controller.memoryStats)
                router.get("/api/v1/uctoo/agent-dashboard/token-consumption", controller.tokenConsumption)
                router.get("/api/v1/uctoo/agent-dashboard/collaboration-topology", controller.collaborationTopology)
            }
        ))

        // BillingReport 路由 (计费报表)
        registry.add(RouteEntry(
            "billing_report",
            "/api/v1/uctoo/billing-report",
            260,
            true,
            { router: Router =>
                let controller = BillingReportController()
                router.get("/api/v1/uctoo/billing-report/daily", controller.dailyReport)
                router.get("/api/v1/uctoo/billing-report/monthly", controller.monthlyReport)
                router.get("/api/v1/uctoo/billing-report/export-csv", controller.exportCsv)
            }
        ))

        // LlmUsageStats 路由 (Token 统计)
        registry.add(RouteEntry(
            "llm_usage_stats",
            "/api/v1/uctoo/llm-usage-stats",
            261,
            true,
            { router: Router =>
                let controller = LlmUsageStatsController()
                router.get("/api/v1/uctoo/llm-usage-stats/summary", controller.summary)
                router.get("/api/v1/uctoo/llm-usage-stats/by-agent", controller.byAgent)
                router.get("/api/v1/uctoo/llm-usage-stats/by-model", controller.byModel)
            }
        ))

        // EventHandlersManagement 路由 (事件处理器管理)
        registry.add(RouteEntry(
            "event_handlers_management",
            "/api/v1/uctoo/event-handlers-management",
            270,
            true,
            { router: Router =>
                let controller = EventHandlersManagementController()
                router.get("/api/v1/uctoo/event-handlers/active", controller.listActive)
                router.get("/api/v1/uctoo/event-handlers/history", controller.history)
                router.post("/api/v1/uctoo/event-handlers/register", controller.registerHandler)
                router.post("/api/v1/uctoo/event-handlers/unregister", controller.unregisterHandler)
                router.post("/api/v1/uctoo/event-handlers/toggle", controller.toggleHandler)
            }
        ))

        // ExecutorSwitch 路由 (执行策略运行时切换)
        registry.add(RouteEntry(
            "executor_switch",
            "/api/v1/uctoo/executor-switch",
            280,
            true,
            { router: Router =>
                let controller = ExecutorSwitchController()
                router.post("/api/v1/uctoo/executor/switch", controller.switchExecutor)
                router.get("/api/v1/uctoo/executor/list", controller.listExecutors)
                router.get("/api/v1/uctoo/executor/agent-executor", controller.getAgentExecutor)
            }
        ))

        // SkillValidation 路由 (技能验证)
        registry.add(RouteEntry(
            "skill_validation",
            "/api/v1/uctoo/skill-validation",
            290,
            true,
            { router: Router =>
                let controller = SkillValidationController()
                router.post("/api/v1/uctoo/skill/validate", controller.validate)
                router.post("/api/v1/uctoo/skill/validate-security", controller.validateSecurity)
                router.post("/api/v1/uctoo/skill/execute-secure", controller.executeSecure)
                router.get("/api/v1/uctoo/skill/validate-all", controller.validateAll)
            }
        ))
    }
}
