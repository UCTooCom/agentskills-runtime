# 智能体管理模块（web-admin Agent Console）需求规格

- 版本：1.0
- 日期：2026-11-17
- 上游：`research.md`（用户显式指令优先，主 agent 亲自撰写，未委派子智能体）
- 关联工程：`web-admin-chat-tinyrobot-v1`（同目录，仅流程先例）、skill_console 改造（2026-11-17，方案模板）

## 1. 需求背景与目标

PC 客户端左侧第三菜单「智能体」当前是永空的占位页（`AgentsView.vue` 仅固定文案）。本工程把它改为嵌入 web-admin 新建的智能体管理模块，该模块以 `agents` 表为数据源，提供与 skill_console 一致的两列卡片布局与增删改查，并借助后端同步系统实现数据库与磁盘声明文件的同步。

## 2. 范围

### 2.1 In Scope
1. PC 侧第三菜单跳转到 web-admin 智能体管理页。
2. web-admin 新建 `agent_console` 模块：两列卡片列表、分页搜索、新建/编辑/删除。
3. 增删改走 agents 表 Model action（后端 AOP 自动落盘 AGENTS.md）。
4. 卡片显示 `agents.status` 的真实运行态（0 停用 / 1 运行 / 2 暂停）。
5. 中英文文案、路由静态注册、locale 挂载。

### 2.2 Out of Scope
- 不改 agentskills-runtime 后端；不新增物理删盘接口。
- 不做智能体运行/对话/详情监控（旧 stub 文案里的能力）。
- 不做回收站、导出、批量恢复、批量彻底删除（database 管理页已有）。
- 不碰 PC 侧其它菜单、`WebEmbed.vue` 本体、`src/App.vue`。
- 不新增 npm 依赖、不跑 `pnpm install`、不跑 `cjpm`。

## 3. 组件定位（6 节）

| 节 | 定位 |
|---|---|
| 数据源 | `agents` 表，经 pinia-orm Model `agents`（`store/models/uctoo/agents.ts`）走 `/api/v1/uctoo/agents/*` |
| 承载页 | web-admin `src/views/ai/agent_console/AgentList.vue`，静态路由 `ai/agent_console` |
| PC 入口 | `apps/pc-client/src/views/agents/AgentsView.vue` → `WebEmbed path="/vue-pro/ai/agent_console"` |
| 落盘 | 后端 `SyncInterceptor`(AOP) → `AgentSyncHandler.syncToFileSystem` 写 AGENTS.md；前端不直接写盘 |
| 复用底座 | skill_console 四件套结构 / `agents` Model CRUD / `database/uctoo/agents` 字段定义 |
| 状态语义 | `agents.status` 运行态（0/1/2），如实显示，不套用 skill 的"已安装"语义 |

## 4. 验收标准（EARS）

### REQ-AGENTCON-01 PC 菜单跳转
- **Ubiquitous**：PC 客户端 `/agents` 路由页必须通过 `WebEmbed` 嵌入 `/vue-pro/ai/agent_console`。
- **Event-driven**：当用户点击左侧「智能体」菜单时，系统应加载 web-admin 智能体管理页，而非显示"暂无智能体"空文案。
- 验收：`AgentsView.vue` 仅含 `WebEmbed` 与路径常量；PC 点击第三菜单呈现卡片列表。

### REQ-AGENTCON-02 两列卡片列表与分页搜索
- **Ubiquitous**：列表页应以 `grid-template-columns: repeat(auto-fill, minmax(300px, 1fr))` 呈现卡片（与 agent_skills.vue / skill_console 一致）。
- **Event-driven**：当用户输入关键词或翻页时，系统应按 `name contains` 过滤并重新拉取 `agents` 表数据。
- 验收：卡片两列以上自适应；搜索/翻页调用 `getAgentsList(page, pageSize, filter)`。

### REQ-AGENTCON-03 增删改（CRUD）
- **Event-driven**：当用户点击"新建/编辑"并保存时，系统应分别调用 `addAgents`/`editAgents`；编辑采用差异提交（只提交变更字段 + id），`status`/`max_turns` 转数字。
- **Event-driven**：当用户确认删除时，系统应调用 `deleteAgents({id})` 软删台账，并刷新列表。
- 验收：三类操作均命中 agents 表 API；删除前有确认弹窗；数字字段类型正确。

### REQ-AGENTCON-04 落盘同步（数据库 ↔ 磁盘）
- **Ubiquitous**：新增/编辑的落盘由后端 AOP 完成，前端不直接拼 AGENTS.md 写盘。
- **Event-driven**：当保存成功后，系统应提示"正在同步到磁盘"，磁盘声明文件由 `AgentSyncHandler` 异步生成/更新（可能有秒级延迟）。
- 验收：保存后 `source_path` 对应的 `.md` 声明文件生成/更新（用户本地实测）；删除的磁盘残留限制按 REQ-AGENTCON-06 如实提示。

### REQ-AGENTCON-05 真实状态显示
- **Ubiquitous**：卡片应显示 `agents.status` 的真实运行态（0 停用 / 1 运行 / 2 暂停），不得统一写死"已安装"。
- 验收：状态徽标随 status 取值变化，文案来自 locale。

### REQ-AGENTCON-06 删除边界透明
- **Ubiquitous**：删除确认文案与结果提示必须说明"仅删除数据库记录、磁盘声明文件不会自动删除"（agent 无物理删盘接口）。
- 验收：确认弹窗文案明确该边界，不误导用户以为双向同步已闭环。

### REQ-AGENTCON-07 路由与 locale 接线
- **Ubiquitous**：web-admin `router/constant.ts` 必须静态注册 `ai/agent_console`（`requiresAuth: true`）；全局 `src/locale/{zh-CN,en-US}.ts` 必须展开挂载 `agent_console/locale`。
- 验收：直接访问 `/vue-pro/ai/agent_console` 可达；`$t('agentConsole.*')` 不显示 key。

### REQ-AGENTCON-08 红线
- **Ubiquitous**：所有 Node 命令在仓库根执行；不新增 npm 依赖；不改后端；不碰 `App.vue`；`dedupe: ['vue']` 不动；不委派子智能体。

## 5. 需求覆盖矩阵（分配到 tasks）

| 需求 | 任务 | 覆盖说明 |
|---|---|---|
| REQ-AGENTCON-01 | T-05 | PC 菜单跳转 |
| REQ-AGENTCON-02 | T-03 | 列表/搜索/分页 |
| REQ-AGENTCON-03 | T-02 / T-03 | 表单 + 删除 |
| REQ-AGENTCON-04 | T-02 / T-04 | AOP 落盘 + 文案 |
| REQ-AGENTCON-05 | T-03 / T-04 | 状态徽标 + locale |
| REQ-AGENTCON-06 | T-03 / T-04 | 删除边界文案 |
| REQ-AGENTCON-07 | T-03 / T-04 | 路由 + locale 挂载 |
| REQ-AGENTCON-08 | 全任务 | 开发规范强制 |
