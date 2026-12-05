# 用户原始需求

> 「已经重新编译和安装、测试了pc客户端，目前看起来一切正确。那么请继续优化pc客户端 `D:\UCT\projects\uctoo\apps\pc-client` 左侧的第三个菜单，也就是智能体菜单。可以完全参考已实现的 `D:\UCT\projects\uctoo\apps\web-admin\src\views\ai\skill_console` 技能控制台模块的方案。在 `D:\UCT\projects\uctoo\apps\web-admin\src\views\ai` 目录下新建智能体管理模块，从pc客户端跳转到此智能体管理模块，可以参考 `D:\UCT\projects\uctoo\apps\web-admin\src\views\database\uctoo\agents` 此目录中的数据库agents表数据管理页面，实现对智能体的数据库表和落盘的同步增删改查管理页面。」

- 目标：把 PC 客户端左侧第三菜单「智能体」从自绘空壳 stub 改为嵌入 web-admin 新建的智能体管理模块；该模块对齐 skill_console 的卡片两列布局 + 增删改查 + 落盘同步方案，数据源为 `agents` 表。
- 范围（In Scope）：
  - PC 侧：`AppsSidebar` 第三项 `/agents` 对应的 `views/agents/AgentsView.vue` 改为 `WebEmbed` 嵌入。
  - web-admin 侧：`src/views/ai/agent_console/` 新建模块（列表卡片 + 增改弹窗 + API 封装 + 中英 locale）；`router/constant.ts` 静态注册路由；全局 locale 挂载。
  - 契约：复用 `agents` pinia-orm Model 的 CRUD action（`/api/v1/uctoo/agents/*`）；落盘依赖后端 `SyncInterceptor` AOP。
- 非范围（Out of Scope）：不改 agentskills-runtime 后端；不改 PC 侧其他菜单与 `WebEmbed.vue` 本体；不做智能体运行/对话（PC 旧 stub 里"查看运行状态和对话历史"的文案不做）；不做完整回收站/导出/批量恢复（database 管理页已有，本模块不重复）；不新增 npm 依赖、不跑 `pnpm install`。
- 关键约束：所有 Node 命令在仓库根执行；AI 不跑 `cjpm`；构建与浏览器验证由用户在本地执行；不委派子智能体（用户显式要求，优先于 SDD 铁律 3）。

---

# 研究结果

## 一、现状与定位

### 1.1 PC 侧：第三菜单是空壳 stub

- `apps/pc-client/src/components/AppSidebar.vue:27`：`{ path: '/agents', label: '智能体', icon: 'bot', group: 'core' }` 是 core 组第三项（首页 / 技能 / 智能体），即用户说的"左侧第三个菜单"。
- `apps/pc-client/src/router/index.ts:22-27`：`/agents` → `views/agents/AgentsView.vue`。
- `apps/pc-client/src/views/agents/AgentsView.vue`（全文 24 行）：仅一个 `ref<any[]>([])` + 固定文案「暂无智能体」，没有取数、没有 IPC 调用，是一个永空的占位页。
- **同仓已有正确范式**：`/skills` 菜单的 `views/skills/SkillsView.vue` 已改成 `WebEmbed :path="'/vue-pro/ai/skill_console'"`，注释明确「PC 侧不再重复实现一份，把 web-admin 页面原样嵌进来」。`WebEmbed.vue` 负责 web-admin 静态服务保障（晚就绪重试、端口同步、登录态回传）。本任务对智能体菜单照搬这一范式即可。

### 1.2 web-admin 侧：skill_console 是可直接复刻的模板

`src/views/ai/skill_console/`（2026-11-17 刚完成改造，用户已实测通过）提供四件套：

| 文件 | 作用 | 本任务对应 |
|---|---|---|
| `SkillList.vue` | 两列 grid 卡片、分页搜索、新建/编辑/删除/详情入口 | `AgentList.vue` |
| `SkillFormDialog.vue` | 增改共用弹窗，差异提交 `getChangedFields`/`removeNull` | `AgentFormDialog.vue` |
| `runtime-skill-api.ts` | 台账 CRUD 复用 pinia-orm Model；运行时态走 axios | `runtime-agent-api.ts`（本任务 CRUD 与运行时态都走 Model，更简单） |
| `locale/{zh-CN,en-US}.ts` | 页面文案，由 `src/locale/*.ts` 展开挂载 | `agent_console/locale/*` |

布局关键：`.card-container { display:grid; grid-template-columns:repeat(auto-fill, minmax(300px,1fr)); }`，与 `src/views/ai/agent_skills.vue` 一致。

### 1.3 后端：agents 表与 agent_skills 表落盘机制对称（源码级确认）

| 事实 | 源码证据 |
|---|---|
| agents 表注册标准 CRUD | `src/app/routes/uctoo/agents/AgentsRoute.cj:27-41`：`/agents/add`、`/edit`、`/del`、`/export`、`/empty-recycle-bin` + 单条/列表 GET |
| 台账 CRUD 全在图里 | `apps/web-admin/src/store/models/uctoo/agents.ts:51-131`：`getAgentsList/getAgents/addAgents/editAgents/deleteAgents/batchDeleteAgents/batchRestoreAgents/emptyRecycleBin`，与 database 管理页同源 |
| AOP 落盘拦截 insert/update | `src/app/services/sync/interceptor/SyncInterceptor.cj:12`（`@ExecutionRouteRule(..., "insert*|update*", ...)`）、`:63-70`（`AgentsDAO` → `"agent"`，`AgentSkillsDAO` → `"agent_skill"`） |
| agent 落盘正文 | `src/app/services/sync/handler/AgentSyncHandler.cj:28-37`（entityType=`agent`，扩展名 `.md`）、`:139-169` `syncToFileSystem` → `buildAgentMarkdown` + `writeToFile`，路径由 `sourcePath` 拼 basePath（`:186-202`） |
| **删除不落盘** | `SyncInterceptor.cj:12` 只拦 insert/update；`AgentsService.cj:220` 的 delete 只软删库；无 agent 物理删盘路由（全仓 grep 仅 `AgentSyncHandler.offlineBySourcePath`，方向是「文件删→库软删」，不是「库删→文件删」） |
| status 语义与 skill 不同 | `sql/uctooDB.sql:660`：`agents.status` = `0-停用，1-运行，2-暂停`；这是**运行态**，不是安装态 |

**结论（与 skill_console 的关键差异，必须适配）**：
1. 增/改走 agents 表 Model action → 后端 AOP 自动落盘 AGENTS.md，**天然双向同步**，与 skill 一致。
2. 删除只软删库；且 agent **没有** skill 的 `/skills/del` 物理删盘接口可用。因此本模块删除只能"软删台账"，磁盘声明文件残留属已知边界——**不能像 skill_console 那样宣称"台账+磁盘双清"**。这个限制要写进 UI 提示与文档。
3. skill_console 卡片统一显示"已安装"是因为 `agent_skills.status` 恒为 0（安装态语义）；`agents.status` 是有意义的运行态（0/1/2），**必须显示真实状态**，不能照搬"统一已安装"。这是"完全参考方案"时需要按实体语义适配的地方。

## 二、字段与数据契约

- 表单字段以 `store/models/uctoo/agents.ts:17-45` 为准，参考 `database/uctoo/agents/components/add-agents.vue:39-61` 的 formModel。本模块聚焦"智能体定义"核心字段：`name`（必填）、`agent_type`、`description`、`source_path`（落盘路径）、`system_prompt`、`model`、`status`、`color`、`max_turns`、`initial_prompt`、`version`、`author`。运行统计/权限类字段（config/tools/permissions/profile_skills 等 JSON 字段）保留在 Model 中、不进精简表单，与 skill_console「表单只暴露定义字段」的取舍一致；需要完整编辑可去 database 管理页。
- 数字字段 `status`、`max_turns` 提交前 `Number()` 转换（对齐 add-agents.vue:118-122）。
- 编辑走差异提交，`source_path` 决定落盘位置（留空时后端按 basePath 落盘，见 AgentSyncHandler.buildFilePath）。

## 三、工程决策

- 单工程六步跑通（用户明确不委派子智能体，也不需要拆多子系统）：工程规模 < 15 个任务、单一技术栈（Vue3 + OpenTiny）、单一交付面（一个管理页 + 一个菜单跳转）。
- 输出目录：`specs/web-admin-agent-console-v1/`（用户指定在 `apps/agentskills-runtime/specs` 下；符合 SDD 铁律 1 默认目录）。
- 命名：目录 `agent_console`（与 `skill_console` 对称），路由 `ai/agent_console`，PC 嵌入路径 `/vue-pro/ai/agent_console`。

## 四、风险与待核实

- **落盘是异步的**：AOP 在 `spawn` 里 `syncToFileSystem`（SyncInterceptor.cj:52），保存后磁盘文件有秒级延迟；UI 文案已提示"正在同步到磁盘"，与 skill_console 一致。
- **删除磁盘残留**：如上，agent 无物理删盘接口。本次不新增后端接口（用户非范围），列为已知限制；若后续要闭环，需 runtime 侧补 agent delete 的落盘钩子 + 前端物理删盘接口。
- **登录态**：iframe 深链依赖 web-admin 静态服务 SPA 回退 + 登录态；`WebEmbed.vue` 已处理 token 同步与服务保障，`/agents` 走同一路径，无新增风险。
- **locale 未挂载会导致 `$t` 显示 key**：必须同步改 `src/locale/zh-CN.ts` / `en-US.ts` 展开挂载新 locale（skill_console 是先例）。
