# 智能体管理模块（web-admin Agent Console）设计方案

- 版本：1.0 / 日期：2026-11-17
- 上游：`research.md`、`spec.md`
- 主 agent 亲自撰写（用户显式不委派子智能体）

## 1. 设计原则

1. **复用优先**：CRUD 复用 `agents` pinia-orm Model（与 database 管理页同源），布局/交互复刻 `skill_console` 四件套，不另起 API thin 层、不重写组件。
2. **语义适配**：skill_console 的"统一已安装"不可照搬——`agents.status` 是运行态（0/1/2），如实显示。
3. **落盘交给后端**：前端不拼 AGENTS.md 写盘；增删改命中 agents 表 API 后由 `SyncInterceptor` AOP 异步落盘。
4. **边界透明**：agent 无物理删盘接口，删除只软删库；UI 明示，不冒充双向闭环。

## 2. 存量对比表（复用 / 改造 / 新建）

| 项 | 存量 | 处理 | 理由 |
|---|---|---|---|
| PC 智能体菜单 | `AppSidebar.vue:27` 第三项 + `AgentsView.vue` 空壳 | **改造** `AgentsView.vue` | 对齐 `/skills` 的 `WebEmbed` 范式，PC 不再重复实现 |
| `WebEmbed.vue` | 已实现服务保障/重试/token 同步 | **复用，不动** | 基础设施，无改动需求 |
| `agents` Model CRUD | `store/models/uctoo/agents.ts` 全套 action | **复用，不动** | 与 database 管理页同源，命中 AOP |
| skill_console 四件套 | `SkillList/SkillFormDialog/runtime-skill-api/locale` | **改造复刻** → agent_console | 结构对齐，字段/状态/删除边界按 agents 语义调整 |
| database agents 字段 | `add-agents.vue:39-61` formModel | **参考取值** | 确定表单字段与数字转换 |
| 路由 | `router/constant.ts` 已有 skill_console 静态路由 | **新增** `ai/agent_console` 一条 | 静态注册保证深链/iframe 可达 |
| locale 挂载 | `src/locale/{zh-CN,en-US}.ts` 已挂 skillConsole | **新增** agentConsole 展开 | 否则 `$t` 显示 key |
| 后端 | `AgentsRoute/SyncInterceptor/AgentSyncHandler` | **不动** | 契约已满足需求 |

## 3. 实现模型

### 3.1 目录与文件

```
apps/web-admin/src/views/ai/agent_console/
  ├─ AgentList.vue            列表卡片（两列 grid + 分页搜索 + CRUD 入口 + 状态徽标）
  ├─ AgentFormDialog.vue      增改共用弹窗（差异提交 + 数字转换）
  ├─ runtime-agent-api.ts     封装 agents Model CRUD + unwrap 响应
  ├─ README.md                改造说明与依据
  └─ locale/{zh-CN,en-US}.ts  页面文案
```

### 3.2 API 封装（runtime-agent-api.ts）

- 复用 `useAxiosRepo(agents).api()`，导出：
  - `listLedgerAgents(page, pageSize, keywords)` → `getAgentsList`，filter `{name:{contains}}`，拆壳 `{rows,total}`（响应体在 `{errno,data}` 与平铺间摇摆，参照 skill 的 `unwrapLedgerPayload`）。
  - `createLedgerAgent(data)` → `addAgents`
  - `updateLedgerAgent(data)` → `editAgents`
  - `deleteLedgerAgent(id)` → `deleteAgents({id})`
- 落盘说明写进文件头注释（对齐 skill 的三套接口备忘风格）。

### 3.3 列表页（AgentList.vue）

- 结构照搬 `SkillList.vue`：Breadcrumb + 标题/副标题 + 搜索栏（新建按钮）+ `.card-container` grid + TinyPager。
- **无导入面板**：agent 没有 `/agents/add` 之外的"按来源安装"概念，去掉 skill 的导入区（对应 Out of Scope）。
- 卡片字段：名称、`agent_type` 标签、`status` 运行态徽标（0 灰"停用"/1 绿"运行"/2 橙"暂停"）、描述、model/version；按钮"编辑/删除"。无详情跳转（详情监控属 Out of Scope）。
- 删除：`TinyModal.confirm` → 确认文案明示"仅删数据库记录，磁盘声明文件不会自动删除" → `deleteLedgerAgent(id)` → 提示"数据库记录已删除" → 刷新。
- 状态色映射写死在组件（非 i18n key），文案走 locale。

### 3.4 表单弹窗（AgentFormDialog.vue）

- 照搬 `SkillFormDialog.vue`：`TinyDialogBox + TinyForm`，`watch([visible, record])` 回填，`getChangedFields`/`removeNull` 差异提交。
- 字段（聚焦定义字段）：`name`（必填）、`agent_type`、`description`、`source_path`、`system_prompt`（textarea）、`model`、`status`（下拉/输入）、`color`、`max_turns`、`initial_prompt`、`version`、`author`。
- 数字字段 `status`/`max_turns` 提交前 `Number()`；空串转 0，对齐 add-agents.vue。
- 保存提示"保存成功，正在同步到磁盘"（AOP 异步，秒级延迟）。

### 3.5 路由与 PC 跳转

- `router/constant.ts` 的 `root.children` 增加：
  ```ts
  { path:'ai/agent_console', name:'AgentList', component:()=>import('@/views/ai/agent_console/AgentList.vue'), meta:{requiresAuth:true} }
  ```
- `pc-client/src/views/agents/AgentsView.vue` 改为：
  ```vue
  <script setup lang="ts">
  import WebEmbed from '../../components/WebEmbed.vue'
  const AGENT_CONSOLE_PATH = '/vue-pro/ai/agent_console'
  </script>
  <template><WebEmbed :path="AGENT_CONSOLE_PATH" /></template>
  ```
  注释说明与 `/skills` 同范式、路径与 VITE_CONTEXT 一致。

### 3.6 locale

- 新建 `agent_console/locale/{zh-CN,en-US}.ts`，key 前缀 `agentConsole.*`。
- `src/locale/zh-CN.ts` / `en-US.ts` 各加一行 import + 展开到导出对象（紧邻 skillConsole）。

## 4. 落盘边界（与 skill_console 的差异）

| 操作 | skill_console | agent_console（本工程） |
|---|---|---|
| 新增/编辑落盘 | AOP 写 SKILL.md | AOP 写 AGENTS.md（同机制） |
| 删除落盘 | 软删库 + 追加 `/skills/del` 物理删目录 | **仅软删库**（无 agent 物理删盘接口），磁盘残留是已知边界 |
| 状态显示 | 统一"已安装"（status 恒 0） | 真实运行态（0/1/2） |

彻底闭环需后端补：① agent delete 的落盘 AOP 钩子；② 物理删声明文件接口。属 runtime 侧改进，不在本工程范围，登记为遗留项。

## 5. 验证方案

- 静态：`git diff --check`；聚焦 `vue-tsc`（临时 tsconfig 含本次文件 + 一个用 `$t` 的对照文件，避免 i18n 全局类型假阳性）。
- 构建：用户本地 `pnpm build:web`（沙箱 `wmic.exe` 拦截不作为通过依据）。
- 浏览器：PC 第三菜单进入、两列卡片、状态显示、新建/编辑后 AGENTS.md 生成/更新、删除后库软删 + 提示文案、中英切换。
