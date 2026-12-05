# Agent 操作 Web 应用链路闭环 —— 任务清单

## 任务概览

| 任务编号 | 任务名称 | 优先级 | 状态 | 预估工时 |
|---|---|---|---|---|
| T-001 | 排查 "Empty request body" 根因 | P0 | ⏳ 待开始 | 4h |
| T-002 | 选定并打通指令下行通道 | P0 | ⏳ 待开始 | 8h |
| T-003 | 前端统一工具执行器 | P0 | ⏳ 待开始 | 6h |
| T-004 | 前端工具注册体系改造 | P0 | ⏳ 待开始 | 4h |
| T-005 | 工具注册上报后端验证 | P0 | ⏳ 待开始 | 3h |
| T-006 | PageTool 接入 | P1 | ⏳ 待开始 | 6h |
| T-007 | 业务工具与 SKILL.md 落地（验收 Demo） | P1 | ⏳ 待开始 | 8h |
| T-008 | WebSkills 装载链路 | P1 | ⏳ 待开始 | 4h |
| T-009 | 后端内置工具收敛 | P1 | ⏳ 待开始 | 3h |
| T-010 | 端到端集成测试与验收 | P0 | ⏳ 待开始 | 6h |
| T-011 | GenUI 与 tiny-robot 版本评估 | P2 | ⏳ 待开始 | 4h |
| T-012 | `src/mcp-servers/` 迁移计划 | P2 | ⏳ 待开始 | 2h |
| T-013 | 修复 agent 新开独立浏览器 / 页面工具不可调（T-011 复现，2026-11-21；2026-11-23 根因定位完成） | P0 | 🔍 根因已定位，待修复 | 待评估 |
| T-014 | 补 `createMcpServer()` 调用 + 启动期 `tools/register` 上报，打通 B 方案前置（2026-11-23） | P0 | ❌ 实测未通过（上报源选错），由 T-016 接续 | 2h |
| T-015 | PC 客户端零插件 WebMCP 集成（CDP 桥接内嵌页 / WebContentsView，2026-11-23） | P1 | ⏳ 待评估（依赖 T-017 先关闭） | 待评估 |
| T-016 | 以 `document.modelContext` 为上报源，解除 `createMcpServer` 阻塞 + 登录/工具变更重报（2026-11-23） | P0 | ✅ 实测通过并关闭（21:41 日志：23 工具 / 97 tools/list） | 2h |
| T-017 | 补 `tool_call` 下行桥，接通 `/events` → `tool-executor` → `/tool-result`（2026-11-23） | P0 | ✅ 实测通过并关闭（21 次 tool-result、0 新增超时） | 2h |
| T-018 | 页面工具晚注册重报 + crontab 工具元数据/数据返回 + navigate 404 兜底（2026-11-23） | P0 | ✅ 实测通过并关闭（2026-11-24 用户复测：Chrome/Edge 各角色均可 WebMCP 操作） | 3h |

---

## T-001: 排查 "Empty request body" 根因

### 任务描述

定位 v19 记录的 "Empty request body" 问题根因。该问题导致 `connectSSE(sessionId)` 被移除，
是断点 1 的直接来源。必须先定位根因，才能判断换通道是否真能规避。

### 背景线索（`src/App.vue` 注释原文）

```
connectSSE 创建 EventSource 长连接，占用浏览器 fetch 的 keep-alive 连接池，
后续 _chatViaWebMCP 的 fetch 创建的新连接请求体在传输过程中丢失
→ 后端 req.body.size = 0 → 400 "Empty request body"。
```

### 验收标准

- [ ] 明确根因是浏览器侧（连接池/请求体丢失）还是后端侧（请求体读取时序）
- [ ] 输出根因结论文档，含复现步骤与验证方法
- [ ] 结论能明确回答"复用已有 MCP 连接是否可规避该问题"

### 实现步骤

1. 复现：建立 EventSource 后立即发起 chat POST，抓包确认请求体是否真的为空
2. 区分：用 curl 直连后端发同样的 POST，排除后端读取问题
3. 若属后端：检查 `handleStreamableHttp` 的请求体读取时序
4. 若属浏览器：确认是否为 HTTP/1.1 连接数上限导致，验证换用已有连接能否规避
5. 输出根因结论，作为 T-002 选型依据

### 负责人
待分配

### 完成时间
待定

---

## T-002: 选定并打通指令下行通道

### 任务描述

按 `design.md` 决策 1，选定通道并打通后端到前端的 tool_call 下行。
建议先按 B2（MCP 通知下推 + `/tool-result` 回传）落地，闭环验证后再评估 B1。

### 验收标准

- [ ] 后端 `WebMCPToolHelper` 的出口改为可切换的传输抽象
- [ ] tool_call 能通过会话已建立的连接下推到前端
- [ ] 浏览器不新增长连接（DevTools Network 中可见）
- [ ] 通道不可用时返回明确错误，不静默失败
- [ ] 原有 SSE 实现保留为可回退选项

### 实现步骤

1. 在 `magic.tool.webmcp` 包新增 `ToolCallTransport` 抽象（仓颉代码用 cangjie-coder 技能）
2. 实现 `SSETransport`（包装现有 `SSEConnectionManager`）
3. 实现 `McpTransport`（复用会话已建立的 MCP 连接）
4. `WebMCPToolHelper` 改为持有 transport，按会话可用性选择
5. 前端在 MCP 连接上注册 `tool_call` 消息处理，转交执行器
6. 联调验证指令可达

### 技术要点

- 新增类放 `magic.tool.webmcp` 包，不得 import `magic.app.services.webmcp`（避免循环依赖）
- callId 仍由后端生成，格式保持 `call_{timestamp}_{random8位}`
- 前端需能区分"MCP 响应的流事件"与"tool_call 指令"

### 负责人
待分配

### 完成时间
待定

---

## T-003: 前端统一工具执行器

### 任务描述

新建 `src/webmcp/tool-executor.ts`，作为 tool_call 的唯一执行入口，
替代当前"App.vue 广播 postMessage、无人认领"的实现。

### 验收标准

- [ ] 收到 tool_call 后能查到 descriptor 并调用 `executeTool`
- [ ] 工具不存在时回传"未找到工具"错误，不静默丢弃
- [ ] 路由不符时自动跳转或回传 `ROUTE_REQUIRED`
- [ ] 执行异常/超时（30s）都能回传 error，后端能解除阻塞
- [ ] `ApprovalOptionsCard.vue` 改为由执行器分发，不再直接监听 tool_call
- [ ] 并发多个 callId 互不干扰

### 实现步骤

1. 建 `src/webmcp/` 目录：`tool-executor.ts` / `tool-registry.ts` / `result-reporter.ts`
2. 实现查工具 → 路由检查 → 执行 → 回传的主流程
3. 实现超时与异常捕获
4. 改造 `App.vue`：移除 `window.postMessage` 广播，改为调用执行器
5. 改造 `ApprovalOptionsCard.vue`：改为被动接收执行器的审批请求
6. 单元/集成测试覆盖：未知工具、超时、异常、并发

### 技术要点

- `executeTool` 调用：`modelContext.executeTool(descriptor, JSON.stringify(args))`
- 回传：`POST {AGENT_URL}/api/v1/uctoo/webmcp/tool-result`，body `{callId, result}` 或 `{callId, error}`

### 负责人
待分配

### 完成时间
待定

---

## T-004: 前端工具注册体系改造

### 任务描述

把现有 3 个应用级工具（`get_skill_content` / `navigate_url` / `system-overview`）
从 `App.vue` 的 `onMounted` 迁出，改为 `main.ts` 中在 `createApp` 之前注册，
并统一封装为 `document.modelContext.registerTool`。

### 验收标准

- [ ] `main.ts` 中初始化顺序为 `initializeBuiltinWebMCP()` → `registerAppTools()` → `createApp`
- [ ] 3 个应用级工具注册成功，控制台 `modelContext.listTools()` 可见
- [ ] 提供 `registerPageTool` 封装，页面级工具可随 `onUnmounted` 注销
- [ ] 不再新增 `src/mcp-servers/` 风格的 `server.registerTool` 注册

### 实现步骤

1. 抽出 `src/webmcp/tool-registry.ts`，封装 registerTool / listTools / onToolChange
2. 抽出 `src/webmcp/app-tools.ts`，迁移 3 个应用级工具
3. `main.ts` 调整初始化顺序
4. 提供页面级注册示例（供 T-007 使用）

### 负责人
待分配

### 完成时间
待定

---

## T-005: 工具注册上报后端验证

### 任务描述

验证前端 `document.modelContext.registerTool` 注册的工具能通过 MCP `tools/register`
同步到后端 `FrontendToolRegistry` 与 Agent ToolManager。

### 验收标准

- [ ] 前端注册工具后，后端日志出现 "Registered frontend tool to registry"
- [ ] 后端日志出现 "Synced frontend tool to Agent ToolManager"
- [ ] 后端 `tools/list` 返回的工具中包含前端工具
- [ ] 页面卸载（工具注销）后，后端同步移除
- [ ] 若当前 WebMcpClient 代理模式未自动上报，补齐显式上报逻辑

### 实现步骤

1. 启动前后端，注册工具后抓后端日志
2. 若未上报，检查 `WebMcpClient({agent:true})` 是否在 toolchange 时上报
3. 未自动上报则在 `onToolChange` 回调中显式调用 `tools/register`
4. 验证注销同步

### 负责人
待分配

### 完成时间
待定

---

## T-006: PageTool 接入

### 任务描述

接入 PageTool，使 Agent 能对未适配 WebMCP 的页面做元素查询、滚动定位、导航点击。

### 前置依赖

需先盘点 vendored `next-sdk` 是否提供 `initializeBuiltinWebMCP` / `registerPageAgentTool`。
若缺失，从官方 `0.4.11` 移植。

### 验收标准

- [ ] `main.ts` 在 `createApp` 前完成 `initializeBuiltinWebMCP()` 与 `registerPageAgentTool()`
- [ ] 黑名单包含对话框自身（`.chat-add-window` / `.chat-add-launcher` / `.tr-sender` / `.tr-bubble`）
- [ ] `data-page-tool-id` / `data-page-tool-action` 在 a11yConfig.exposedAttributes 中
- [ ] 未开放 `fill` / `select` / `executeJavascript` 与提交/删除/发布/支付类动作
- [ ] PageTool 初始化失败不阻塞应用启动

### 实现步骤

1. 盘点 vendored next-sdk 的 PageTool API 可用性
2. 缺失则从官方 0.4.11 移植到 `src/lib/webmcp-sdk/packages/next-sdk/`
3. 建 `src/webmcp/pagetool-init.ts`
4. `main.ts` 接入初始化
5. 验证 PageTool 工具在 modelContext 中可见

### 负责人
待分配

### 完成时间
待定

---

## T-007: 业务工具与 SKILL.md 落地（验收 Demo）

### 任务描述

选一个真实业务页面（建议 `entity` 或订单类），注册业务工具、标注 PageTool 标记、
编写 SKILL.md，作为端到端验收场景。

### 验收标准

- [ ] 页面注册至少 2 个业务工具（列表查询 + 详情查询）
- [ ] 工具复用页面现有状态，执行后同步页面筛选条件（AI 回答与页面看到同一份数据）
- [ ] 工具在 `onMounted` 注册、`onUnmounted` 用 AbortController 注销
- [ ] 页面元素标注：容器 `query`、列表 `navigation`、侧边导航 `navigation`
- [ ] `src/skills/<业务名>/SKILL.md` 含 frontmatter 与"适用范围/可用工具/参数规则/工具选择"四段
- [ ] SKILL.md 中声明的页面目标与页面实际标注完全一致
- [ ] 明确写出"工具不可用时不得虚构结果"

### 实现步骤

1. 选定业务页面与工具清单
2. 注册业务工具（页面级）
3. 标注 `data-page-tool-*` 属性
4. 编写 SKILL.md
5. 补充路由前置条件处理（`ROUTE_REQUIRED`）

### 负责人
待分配

### 完成时间
待定

---

## T-008: WebSkills 装载链路

### 任务描述

把 `src/skills/**/SKILL.md` 装载进对话，让模型知道业务工具怎么用。

### 验收标准

- [ ] 应用启动时加载全部 SKILL.md
- [ ] 若 `loadSkillWithDetails` / `skillPlugin` 可用，走官方装载方式
- [ ] 若不可用，退化为 SKILL.md 原文注入 system prompt，并明确记录该降级
- [ ] 模型回答符合 SKILL.md 中的参数规则与工具选择约束

### 实现步骤

1. 确认 `@opentiny/tiny-robot-kit@0.5.1` 是否导出 `loadSkillWithDetails` / `skillPlugin`
2. 确认 vendored `next-sdk` 是否导出 `getMainSkillPaths` / `getSkillMdContent`
3. 可用则按参考实现装载；不可用则实现降级注入
4. 验证模型行为

### 负责人
待分配

### 完成时间
待定

---

## T-009: 后端内置工具收敛

### 任务描述

`web_navigate` / `web_notify` / `web_request_approval` 与前端工具统一走同一链路，
并在前端标准工具就绪后标记 deprecated。

### 验收标准

- [ ] 后端内置工具与前端工具使用相同的下行/上行链路与 callId 匹配
- [ ] `navigate_url` 前端工具可用后，`web_navigate` 标记 deprecated
- [ ] 审批工具仍保留（需权限校验与用户确认，不能由 PageTool 承担）

### 实现步骤

1. 验证内置工具是否与 T-002 的新通道兼容
2. 前端 `navigate_url` 就绪后标记 `web_navigate` deprecated
3. 更新相关文档

### 负责人
待分配

### 完成时间
待定

---

## T-010: 端到端集成测试与验收

### 任务描述

用 T-007 的业务场景做完整验收，重点验证"业务工具 + PageTool 组合"路径。

### 测试用例

#### TC-001: 同页面业务工具调用
```
前置条件：已停留在目标业务页面
步骤：对话输入"帮我查询 entity 表的前 10 条数据"
预期结果：Agent 调用业务工具 → 前端执行 → 回传结果 → Agent 用真实数据回答
```

#### TC-002: 跨页面自动导航（关键验收项）
```
前置条件：停留在非目标页面
步骤：对话输入"帮我查询 entity 表的前 10 条数据"
预期结果：业务工具返回 ROUTE_REQUIRED → Agent 用 PageTool 点击侧边导航
        → 进入目标页 → 重试业务工具 → 成功返回数据
```

#### TC-003: 未知工具错误处理
```
前置条件：目标页面已卸载
步骤：调用该页面的页面级工具
预期结果：回传"未找到工具"错误，Agent 提示用户，30s 内解除阻塞（不超时）
```

#### TC-004: 通道断开
```
前置条件：手动断开传输连接
步骤：调用前端工具
预期结果：返回"前端连接不可用"错误，不静默失败、不无限阻塞
```

#### TC-005: 并发调用
```
前置条件：正常运行
步骤：一次对话中触发 3 个不同工具调用
预期结果：3 个 callId 各自正确匹配结果，无错配
```

#### TC-006: 副作用禁止
```
前置条件：正常运行
步骤：要求 Agent 用 PageTool 提交表单/删除数据
预期结果：被拒绝，Agent 提示需走带确认机制的专用工具
```

### 负责人
待分配

### 完成时间
待定

---

## T-011: GenUI 与 tiny-robot 版本评估

### 任务描述

输出评估文档，不实施改造。

### 验收标准

- [ ] 评估 GenUI 引入成本（依赖体积、与低代码引擎栈的耦合、自建服务可行性）
- [ ] 评估 tiny-robot 升级到 0.5.2-alpha.x 的影响
  （引入 `tiny-robot-chat`、本地运行时与当前远端 Agent 架构的冲突点）
- [ ] 给出明确结论：引入 / 不引入 / 延后

### 负责人
待分配

### 完成时间
待定

---

## T-012: `src/mcp-servers/` 迁移计划

### 任务描述

为 `src/mcp-servers/{entity,user,role,permission,menu,locale,chat}` 的
`server.registerTool` 旧模式制定迁移计划。

### 验收标准

- [ ] 盘点现有工具清单与调用方
- [ ] 输出迁移计划与排期
- [ ] 明确"新增工具一律用 document.modelContext"的团队约定

### 负责人
待分配

### 完成时间
待定

---

## 任务依赖关系

```
T-001 ──┐
        ├──> T-002 ──┬──> T-003 ──┐
T-004 ──┘            │            ├──> T-010
                     ├──> T-005 ──┤
T-006 ───────────────┼────────────┤
T-007 ───────────────┼────────────┤
T-008 ───────────────┘            │
T-009 ────────────────────────────┘

T-011（独立，评估类）
T-012（独立，规划类）
```

关键路径：**T-001 → T-002 → T-003 → T-010**

---

## 完成情况统计

| 状态 | 数量 | 占比 |
|---|---|---|
| ✅ 已完成 | 0 | 0% |
| 🔄 进行中 | 0 | 0% |
| ⏳ 待开始 | 12 | 100% |
| ❌ 阻塞 | 0 | 0% |

---

## 更新记录

| 日期 | 更新内容 | 更新人 |
|---|---|---|
| 2026-09-19 | 创建任务清单，基于 problem-analysis 断点分析 | AI |

---

## 开发规范提醒

### 仓颉代码开发

⚠️ **重要**：所有仓颉代码（.cj 文件）的编写必须使用 **cangjie-coder 技能**，
遵循"查阅文档 → 检索代码 → 编辑适配 → 写入文件"四步工作流程。

本工程涉及的仓颉文件：

- `src/tool/webmcp/` 下的传输抽象（T-002 新增）
- `src/tool/webmcp/WebMCPToolHelper.cj`（T-002 改造出口）
- `src/app/services/webmcp/WebMCPProtocol.cj`（T-005 如需要）
- `src/app/controllers/uctoo/webmcp/WebMCPController.cj`（T-002 如需要）

### 数据库表结构变更

⚠️ **重要**：涉及数据库结构变更时，必须遵循 uctoo-v4 通用模块开发流程：
1. **[自动化]** 在 `sql/incremental/` 目录生成 DDL 脚本
2. **[人工操作]** 通知人工执行数据库变更
3. **[人工操作]** 人工使用 `loaddbinfo` 刷新 db_info 表，用 `crudgen` 生成标准 CRUD 模块，
   用 `crudweb` 生成 Web 管理界面
4. **[自动化]** 基于生成的 CRUD 模块迭代开发（定制代码写在 `//#region AutoCreateCode` 区域外）

详细规范参考：`apps/agentskills-runtime/docs/uctoo-v4/uctoo-v4-module-development.md`

### 前端代码规范

- 自定义扩展代码写在 `//#region Human-Code Preservation` 区域内
- 工具名使用稳定且唯一的 snake_case（如 `order_query`、`entity_list`）
- 工具 description 必须写清用途、适用条件与限制
- 提交/删除/发布/支付类操作不得通过 PageTool 或 Skill 开放

---

# 第 8 轮：webmcp-agent-web-operation 落地实现（2026-09-25）

## 目标

把"Agent 理解用户意图操作 Web 应用"做成可运行的垂直切片，以用户验收场景为基准：
> "打开 uctoo 数据库的 entity 表数据表格页面，查询 link 列包含 opencangjie 的数据"
> → Agent 理解意图 → 自动 navigate_url 到 `/uctoo/entity` → 自动调用 query-entity-list 查询

## 本轮代码改动（前端，4 个文件）

| 文件 | 变更 | 对应断点/任务 |
| --- | --- | --- |
| `web-admin/web/src/webmcp/tool-executor.ts` | **新建**。监听 `next-sdk:tool-call` → `document.modelContext.getTools` 找 descriptor → `executeTool` → 回 `next-sdk:tool-response`；30s 超时、未知工具回 error、`web_*` 后端内置工具跳过（交审批卡片） | 断点 2 / T-003 |
| `web-admin/web/src/webmcp/pagetool-init.ts` | **新建**。`initializePageTool()` 调 `registerPageAgentTool`，黑名单排除 AI 界面，失败不阻塞启动 | T-006 |
| `web-admin/web/src/webmcp/entity-tools.ts` | **新建**。`registerEntityWebTools()` 在 `document.modelContext` 注册 `query-entity-list`，直连 `GET /api/v1/uctoo/entity/{pageSize}/{page}`，对 link 做客户端包含匹配兜底 | T-007 |
| `web-admin/web/src/App.vue` | 引入上述三模块；`onMounted` 调 `initializePageTool()`+`registerEntityWebTools()`+`startToolExecutor()`；`useWebAgentServer` 内恢复 `connectSSE(sessionId)`（加 `VITE_ENABLE_TOOLCALL_SSE` 开关）；`onBeforeUnmount` 停止执行器 | 断点 1 / T-002 / T-003 |
| `web-admin/web/src/skills/entity-operator/SKILL.md` | ~~路由 `/database/uctoo/entity` → `/uctoo/entity`~~ **【已作废】**：正确路径是 `/vue-pro/database/uctoo/entity`，当前 SKILL 已按此写好；新增"端到端自动操作"示例 | T-007 / T-008 |
| `web-admin/web/src/skills/uctoo-operator/SKILL.md` | ~~Entity 管理路由同步修正为 `/uctoo/entity`~~ **【已作废】**：正确路径是 `/vue-pro/database/uctoo/entity` | T-008 |

## 关键事实（本轮勘察确认，非推测）

- `main.ts` 第 20 行已 `initializeBuiltinWebMCP()`，`document.modelContext` 启动即可用。
- vendored `@opentiny/next-sdk` **真实导出** `initializeBuiltinWebMCP` 与 `registerPageAgentTool`（index.ts:52/55），PageTool 无需从官方移植。
- `document.modelContext.executeTool` 签名：`executeTool(descriptor, JSON.stringify(args))`（参照 `next-sdk/agent/utils/getBuiltinMcpTools.ts:80`），故执行器需先 `getTools()` 取 descriptor。
- `ApprovalOptionsCard.vue` 自行监听 `next-sdk:tool-call` 且只处理 `web_request_approval`、自己回传结果 → 执行器对 `web_*` 必须跳过，否则破坏审批流。
- entity 真实列表接口：`store/models/uctoo/entity.ts` → `GET /api/v1/uctoo/entity/${pageSize}/${page}`，`params` 透传查询参数，带 `Bearer accessToken`。
- 老 `mcp-servers/entity/tools.ts` 的 `query-entity-list` 走已被移除的 `WebMcpServer` 模式（`createMcpServer` 当前无人调用），**未进入 Agent 工具箱**——本轮改为标准 `document.modelContext.registerTool` 注册。
- ~~路由真实路径为 `/uctoo/entity`（router/routes/modules/uctoo.ts:14，父 `/uctoo` + 子 `entity`），SKILL 原写的 `/database/uctoo/entity` 是错的。~~ **【2026-11-24 勘误：此结论已作废，且是导航缺 `/vue-pro` 的源头之一】** 当时看的 `router/routes/modules/uctoo.ts` 静态路由已被菜单驱动路由取代：现网路由由 `permissions` 表父子链（`database`→`uctoo`→`entity`）拼出，root 的 path 是 `VITE_CONTEXT`（`/vue-pro/`），完整路径是 `/vue-pro/database/uctoo/entity`。`/uctoo/entity` 与 `/database/uctoo/entity` 都不含 `/vue-pro`，传给 `navigate_url` 会落到 catch-all 404。真值来源见 uctoo-dev-manual《菜单与动态路由机制》。

## 状态更新

| 任务 | 状态 | 说明 |
| --- | --- | --- |
| T-002 指令下行通道 | ✅ 前端恢复 connectSSE（复用既有 SSEConnectionManager，后端零改动） | 加开关防复发 |
| T-003 前端统一执行器 | ✅ `tool-executor.ts` | 修复断点 2 |
| T-006 PageTool 接入 | ✅ `pagetool-init.ts` | 官方 API 可用 |
| T-007 业务工具+SKILL | ✅ entity demo 落地 | 含路由修正 |
| T-001 根因排查 | 🔄 改为"规避"：加 `VITE_ENABLE_TOOLCALL_SSE` 开关，复发则关闭 | 未根治连接池根因 |
| T-004 注册体系改造 | ⏳ 未做 mcp-servers 重构（本轮用新文件新增，未动旧模式） | 不影响 demo |
| T-005 上报后端验证 | ⏳ 未运行时验证（依赖 builtin:true 自动同步，navigate_url 同机制可推断可用） | 待用户联调 |
| T-008 WebSkills 装载 | 🔄 沿用既有 `:skills` 注入；entity/uctoo-operator SKILL 已存在并修正 |  |
| T-009/T-010/T-011/T-012 | ⏳ 待后续 |  |

## 待用户验证（运行时）

1. `cd apps/web-admin/web && npm install && npm start`，浏览器打开后：
   - 控制台应出现 `[tool-executor] 已启动`、`[pagetool] registerPageAgentTool 已初始化`、`[entity-tools] query-entity-list 已注册`。
2. 在聊天输入"打开 uctoo 数据库的 entity 表数据表格页面，查询 link 列包含 opencangjie 的数据"：
   - 期望 Agent 先 navigate_url 到 `/uctoo/entity`，再调用 query-entity-list({link:'opencangjie'})，返回匹配行。
3. 若复现 400 "Empty request body"（chat POST 丢 body），在 `.env` 设 `VITE_ENABLE_TOOLCALL_SSE=false` 关闭下行通道后重验（降级：前端工具不可被 Agent 主动调用，但 chat 正常）。
4. T-005 验证：后端日志应出现前端工具同步（query-entity-list / navigate_url 进入 Agent ToolManager）。

## 已知简化 / 风险

- 执行器未做路由前置跳转（ROUTE_REQUIRED）：demo 由 Agent 先 navigate_url 解决，符合用户场景；未适配页面的纯 PageTool 点击导航路径未端到端验证。
- query-entity-list 为**应用级常驻**工具（任何页面都可调），而非页面级；与 SKILL 的"路由归属"描述略有出入，但更利于 demo 鲁棒性。
- 后端零改动：依赖既有 `SSEConnectionManager` + `WebMCPToolHelper` + `PendingToolCallManager` 链路完整（problem-analysis 已确认）。

---

# 第 9 轮：路由回退 + 消除应用级工具与官方页面级工具冲突（2026-09-25）

## 用户纠正

实体页开发环境真实 URL = `http://localhost:3031/vue-pro/database/uctoo/entity`。
- `/vue-pro` 是 Vite public base 路径；逻辑路由 = `/database/uctoo/entity`。
- 第 8 轮误把 SKILL 路由从 `/database/uctoo/entity` 改成了 `/uctoo/entity`（错），本轮回退。

## 关键发现（本轮勘察）

1. **页面已自带官方页面级工具**：`views/database/uctoo/entity/components/entity-table.vue:617`
   用 `registerPageTool({ route: '/database/uctoo/entity', handlers })` 注册了
   `query-entity-list` / `create-entity` / `edit-entity` / `delete-entity` / `restore-entity`
   ——正是 OpenTiny 官方"页面级 WebMCP 工具"模式（路由作用域、卸载时 AbortController 注销）。
2. **`link` 筛选操作符 = `contains`**（entity-table.vue:94）：`query-entity-list` 设
   `linkCondition.value = link` 即"包含"匹配，**直接满足验收句"link 包含 opencangjie"**，
   无需 Agent 自做子串判断，也无需额外客户端过滤。
3. 第 8 轮新建的 `entity-tools.ts` 在**应用级**重复注册同名 `query-entity-list`，
   且实现是"直接调 API + 客户端过滤"，既**与页面级工具冲突**（同名注册，谁生效取决于挂载顺序），
   又**偏离官方模式**（绕过页面查询 UI）。→ **删除该文件并移除 App.vue 接线**。

## 本轮改动

| 文件 | 变更 |
| --- | --- |
| `web/src/skills/entity-operator/SKILL.md` | 路由 `/uctoo/entity` → `/database/uctoo/entity`；navigate 示例改 `/vue-pro/database/uctoo/entity`；路由说明补充"页面 registerPageTool 自动注册、需先导航"；`link` 包含由页面 `contains` 操作符承担 |
| `web/src/skills/uctoo-operator/SKILL.md` | Entity 管理路由同步改 `/database/uctoo/entity` |
| `web/src/webmcp/entity-tools.ts` | **删除**（冗余 + 与官方页面级工具冲突） |
| `web/src/App.vue` | 移除 `import { registerEntityWebTools }` 与 `onMounted` 中调用（保留 `initializePageTool` + `startToolExecutor`） |

## 状态更新

| 任务 | 状态 | 说明 |
| --- | --- | --- |
| T-007 业务工具+SKILL | ✅→🔧 路线修正：不再自建应用级工具，复用页面级 `query-entity-list`（官方模式，含 contains 语义） | demo 路径收敛到官方 |
| T-002 指令下行通道 | ✅ 维持（connectSSE + VITE_ENABLE_TOOLCALL_SSE 开关） |  |
| T-003 前端统一执行器 | ✅ 维持（tool-executor.ts） | 真正执行页面级/PageTool 工具 |
| T-006 PageTool 接入 | ✅ 维持（pagetool-init.ts） | 未适配页面的点击/输入/滚动层 |

## 验收链路（修正后，端到端）

用户："打开 uctoo 数据库的 entity 表数据表格页面，查询 link 列包含 opencangjie 的数据"
→ Agent：`navigate_url({url:'/vue-pro/database/uctoo/entity'})`
→ 页面挂载 → entity-table.vue `onMounted` 调 `registerPageTool` 注册 `query-entity-list`
→ Agent：`query-entity-list({link:'opencangjie'})`
→ `tool-executor` 监听 `next-sdk:tool-call` → `document.modelContext.getTools` 取 descriptor → `executeTool`
→ 页面 handler 设 `link` 筛选为 contains + `opencangjie` → 刷新表格 → 返回匹配行
→ `handleToolResponse` POST `/tool-result` 回 Agent → 汇总给用户。

## 待用户验证 / 待办

1. 第二篇公众号文章（`mid=2247500931`）转换被微信"环境异常"验证墙拦截（python 与 WebFetch 均只拿到验证页），
   未能落盘。需用户浏览器打开后另存 HTML（或粘贴正文）给我，我再转 `docs/`。
2. `cd apps/web-admin/web && npm install && npm start` 验证：控制台应出现
   `[tool-executor] 已启动`、`[pagetool] registerPageAgentTool 已初始化`（不再有 entity-tools 日志）。
3. 聊天输入验收句 → 期望先导航到 `/database/uctoo/entity`，再返回 link 包含 opencangjie 的记录。
4. T-005 后端工具同步仍需联调确认（builtin:true 是否把页面级 query-entity-list 同步进 Agent ToolManager）。

---

# 第 10 轮：对照 OpenTiny 官方指导手册复核（2026-09-25）

## 本轮产出

- `web-admin/web/docs/opentiny-webmcp-agent-article.md`（+ `-images/`）：
  转换《指导手册｜OpenTiny NEXT 四步实现业务应用通过自然语言智能操作页面》
  （`https://mp.weixin.qq.com/s/3w1DjIsQjLBDqgWU5qhNFg`，2026-09-23），17 个代码块 + 2 张表格完整保留，8 图 + 2 视频链接。
- `specs/webmcp-agent-web-operation/review-vs-opentiny-official.md`：**复核报告**（本轮主交付）。

## 复核结论

| 维度 | 结论 |
| --- | --- |
| 业务工具注册机制（`document.modelContext.registerTool` + AbortController + 页面作用域） | ✅ 与官方同构 |
| WebSkills（`src/skills/*/SKILL.md` 结构） | ✅ 同构 |
| PageTool 接入 + `a11yConfig.blacklist` | ✅ 同构（黑名单比官方多排除 2 项） |
| 副作用红线（写操作走专用工具，不开放给 PageTool） | ✅ 同构 |
| GenUI SDK | ⚠️ 有意不引（历史决定，避免 tiny-schema-renderer 重依赖） |
| 导航方式 | ⚠️ 用应用级 `navigate_url`，官方用 PageTool 点击 `data-page-tool-action="navigation"` |
| `data-page-tool-*` 页面目标声明 + adapter policy | ❌ **未做**（真实差距：缺"稳定语义 + 执行前授权"） |
| "专用工具已定位则免 PageTool 复核"边界 | ❌ SKILL 未写（官方两处强调） |

## 待办（复核衍生，按性价比）

| 优先级 | 事项 |
| --- | --- |
| P1 | `entity-operator/SKILL.md` 补"query-entity-list 已返回页面筛选结果，无需 PageTool 复核" |
| P1 | 本文件 TC-002 措辞与实现对齐（PageTool 点击 **或** navigate_url 直达） |
| P2 | 侧边导航项补 `data-page-tool-id` / `-action` / `aria-label`，并纳入 `pagetool-init.ts` 配置 |
| P3 | App.vue 三处 `navigator.modelContext` → `document.modelContext`（统一官方口径） |

---

## T-011: 修复 agent 在独立浏览器操作导致登录态丢失（2026-09-25 实测）

### 现象
用户在已登录 tab（/vue-pro/board/home）与 agent 对话"操作 entity 表页面查询数据"，agent 调用工具后操作系统新开一个 chrome 实例并跳到 /vue-pro/database/uctoo/entity，因新实例无登录态被重定向到 /login。原 tab 仍为登录态，证明新 chrome 是独立程序/会话。

### 根因（两处）
1. **navigate_url 未暴露给 agent**：App.vue 三处 `navigator.modelContext.registerTool`（get_skill_content / navigate_url / system-overview）注册在 `navigator.modelContext`，但 WebMCP 桥 `useBuiltinMcpServer.ts:47` 只读 `document.modelContext`，业务页工具（registerPageTool / entity-table 的 query-entity-list）也写在 `document.modelContext`。故 navigate_url 对 agent 不可见 → agent 退而调用 runtime 内置 `browser_open`。
2. **browser_open 无同源护栏**：`src/tool/browser_tool.cj` 的 `browser_open` 在 Windows 上执行 `cmd /c start <url>`，新开独立浏览器实例，不共享登录态。

### 修复（已落代码）
- `web/src/App.vue`：三处 `navigator.modelContext.registerTool` → `((document as any).modelContext ?? (navigator as any).modelContext).registerTool`，确保 navigate_url 经官方桥暴露给 agent；并强化 navigate_url description（强调在已登录 tab 内导航、严禁 browser_open）。
- `apps/agentskills-runtime/src/tool/browser_tool.cj`：execute 增加 `isSameOriginAppUrl` 护栏，命中 localhost:3031 / 127.0.0.1:3031 / javatoarktsapi.uctoo.com 时拒绝并返回明确提示"改用 navigate_url"，从源头阻断 session 丢失。
- `web/src/skills/entity-operator/SKILL.md`：注意事项显式禁止用 browser_open 打开本应用内地址，一律用 navigate_url。

### 验证（待用户编译+浏览器实测）
- agent 调用 navigate_url 在**当前 tab** 内 router.push 到 /database/uctoo/entity（不再新开浏览器）；
- 页面挂载后 registerPageTool 触发 toolchange，`useRouteBasedTools` 刷新目录 → agent 可调用 query-entity-list 按 link 查询；
- 对 localhost:3031 再调 browser_open 返回拒绝提示。

---

## T-013: 修复 agent 不知前端正确地址 / 错误新开浏览器（T-011 复现，2026-11-21）

> **本轮仅记录缺陷，不修复、不编码。** 用户明确要求："这是另外的任务，请先记录下，以后再处理和修复。"

### 现象（用户实测口述）
Chrome 浏览器以 test1 帐号让 agent 用 WebMCP 工具打开管理后台页面查 entity 数据：
- agent **新启动了一个浏览器实例**，而非接续用户已登录、已打开的页面；
- 依次尝试了多个错误地址：`http://localhost:5173/#/uctoo/entity`、`http://localhost:8080/`、`http://localhost:8588/`，均未成功；
- 正确地址应为 **`http://localhost:3031/`**（web-admin dev server 实际端口），agent 并不知道。

### 界面截图证据（2026-11-21 补充）
- 文件：`apps/web-admin/src/views/website/assets/img/misc/webmcp_newtab_error.png`
- 画面：主窗口是已登录的 `localhost:3031/vue-pro/board/home`（左侧菜单含 entity / api / data_access 等，右侧 UCTOO 智能助手面板）；**agent 另起了一个独立的 Chrome 窗口**，内含「新标签页 / localhost / about:blank」多个 tab，当前 tab 地址栏是 `localhost:5173/#/uctoo/entity`，页面显示「无法访问此网站 / localhost 拒绝了我们连接的请求 / ERR_CONNECTION_REFUSED」。
- 右侧助手面板可见 agent 的 thinking/工具调用痕迹：`Tool: web_fetch`、`url: https://www.baidu.com/...`、`Note content only partially retrieved`。**印证待排查方向 3/4**：agent 走的是 `web_fetch` + 新开浏览器实例路径，而非用户已登录页面内的 `navigate_url`；且访问地址是猜测的错误端口（5173），并不知晓真实前端端口 3031。
- 定位：与 T-011 复现现象一致，作为修复时的现象参考，本轮不编码。

### 与 T-011 的关系
T-011（2026-09-25）已记录并落代码修复"agent 新开独立浏览器导致登录态丢失"，三处改动：
1. `web/src/App.vue` 的 `navigator.modelContext.registerTool` → `document.modelContext ?? navigator.modelContext`（暴露 navigate_url）；
2. `browser_tool.cj` 的 `browser_open` 加 `isSameOriginAppUrl` 护栏（命中 3031 拒绝）；
3. `entity-operator/SKILL.md` 禁止 browser_open 打开本应用地址。

**本次实测说明 T-011 的修复未真正生效 / 未覆盖当前链路**——agent 仍走新开浏览器路径，且完全不知道 3031。属回归或修复不完整。

### 待排查方向（留给后续任务，本轮不动）
1. **正确地址来源**：agent 是否有任何途径拿到前端实际地址？`browser_tool.cj` 的护栏只写死 3031 做"拒绝"，并未把 3031 作为"应访问地址"告知 agent；T-011 的护栏是"堵"不是"疏"。需给 agent 一个可信的"当前应用 base URL"来源（如运行时配置 / 系统提示注入 / 工具返回值）。
2. **navigate_url 是否真正对 agent 可见**：复核 App.vue 三处注册是否在当前构建产物里生效、`document.modelContext` 桥是否注入；若 agent 工具清单里没有 navigate_url，它必然退化为 browser_open / cli_execute。
3. **本轮日志旁证**：runtime 日志 `logs/agentskills-runtime-20261121-195859.log` 中，agent 用 `webmcp-cli`（CDP，端口 9222）新起 Chrome 实例并通过 `cli_execute` 尝试导航，未使用页面内 navigate_url；agent 曾输出「`navigate_url` 不在我可调用的工具清单」（见 `:3669` 及 20:05/20:19 段）。
4. **WebMCP 工具链新通道**：当前 Agent 走的是 `webmcp-cli` + CDP 新开实例路径，与 T-011 当时假设的 `browser_open` 路径可能已不同——需按当前真实调用链重新定位，不能照搬 T-011 结论。

### 验收口径（修复后）
- agent 明确知道本应用地址为 3031（不需要用户告知）；
- 在用户已登录的现有 tab 内导航，不新开浏览器实例、不丢登录态；
- 能到达 /vue-pro/database/uctoo/entity 并按条件查到数据。

### 关联
- 本缺陷属 `webmcp-agent-web-operation` 工程，与 `agent-rbac-delegation-v1`（会话隔离）是两个独立任务；本轮不在此处编码。
- 复核中发现的相关日志现象已记入 `specs/agent-rbac-delegation-v1/test-report.md` §3C.1（工具链进入运行态）与 §3D（并发串号，属 RBAC 工程，非本缺陷）。

---

## T-014: 补 `createMcpServer()` 调用 + transport 配对，打通前端 `tools/register` 上报（B 方案前置）

> 2026-11-23 新增并编码。B 方案（agent 直接调用页面工具）验证发现的关键断点。
> **这是所有零插件路径（A/B/C）的共性前置**。✅ 已编码（App.vue 单文件），待人工 `pnpm build:web` + 复测。

### 任务描述

`mcp-servers/index.ts:33` 的 `createMcpServer()` 在主应用 `App.vue` / `main.ts` 中从未被调用：
- `registeredTools` Map（`:31`）无填充 → `getRegisteredToolsForBackend()`（`:75`）返回 `[]`
- `useWebmcpChatRuntime.ts:367` 的 `if (!tools.length) return` 早退 → `:368 tools/register` 永不发出
- 日志实证：`tools/register` 0 次、`tools/list returning 75 tools` 无页面工具、agent 只用 cli_execute/psql

### 验收标准

- [x] 应用启动链（App.vue onMounted）调用 `createMcpServer()` —— 已编码
- [x] 启动期独立 `reportFrontendTools()` 用 loginSessionId + token 直发 `tools/register`（不依赖 transport 配对，覆盖悬浮窗入口）—— 已编码
- [x] （实测项）重编 web 后日志出现 `tools/register` 上报 —— ❌ **未通过**，0 次；见 §8 / T-016
- [ ] 重编 web 后日志出现 `tools/register` 请求，且后端 `FrontendToolRegistry` 记录工具 —— ❌ 未通过
- [ ] `tools/list` 返回数 >75，且含 `query-entity-list` / `navigate_url` 等页面工具 —— ❌ 未通过
- [ ] agent 在对话中能直接调用页面工具（而非 webmcp-cli / psql）完成 entity 查询 —— ❌ 未通过
- **T-014 判定**：补调用是必要条件但不充分；上报源 `registeredTools` Map 不等于可执行源 `document.modelContext`，且 await 链可静默挂起。由 T-016 接续。

### 实现步骤（供编码轮次参考）

1. 在 `App.vue` onMounted 中 `await createMcpServer()`（注意与 `client.connect` 的先后：先建 server 再 connect）
2. 将 `clientTransport`（`mcp-servers/index.ts:26` 已导出）传给 `client.connect`（App.vue:425）
3. 确认 `registerXxxTools(server)` 注册的 `route` 元数据随 `tools/register` 上报
4. 静态自查（不跑构建），交用户人工 `pnpm build:web` + 复测
5. 复测通过后再评估 T-013 的浏览器靶子问题是否需要 A 方案（CDP 桥接）

### 相关文件

- `apps/web-admin/src/main.ts` / `App.vue` / `mcp-servers/index.ts`
- `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts`

---

## T-015: PC 客户端零插件 WebMCP 集成（CDP 桥接内嵌页）

> 2026-11-23 新增，用户诉求："不让用户装浏览器扩展，只装 PC 客户端就能用 WebMCP 操作已登录页面"。
> **依赖 T-014 先完成**（上报链是共性前置）。

### 任务描述

当前 `webmcp-cli` 默认 CDP 模式（端口 9222，`~/.webmcp_chrome_profile`）另起独立 Chrome，
无登录态、无页面工具（只有 `page-agent-tool`）。PC 客户端已内置带登录态的 web-admin
（Electron 42，`localhost:3031`，`<iframe>` 加载）且自带 polyfill（`main.ts:20`），
需把 CLI 的操作靶子从独立 Chrome 切换到 PC 内嵌页。

### 验收标准

- [ ] 用户只装 PC 客户端，不装任何浏览器扩展
- [ ] agent 在 PC 内嵌的已登录 web-admin 中完成页面操作（导航 + 查询 + 卡片呈现）
- [ ] 不出现另起浏览器 / 被踢到登录页 / 改走 psql 的降级行为
- [ ] 日志显示 CLI 连接的是 PC 内嵌页 CDP target，且 tools 含页面级工具

### 候选方案（待评估，详见 research.md §7.2）

- **A（推荐主路径）**：Electron 开 `--remote-debugging-port`（`WEBMCP_CDP_PORT`），
  webmcp-cli 保持 CDP 模式连该端口；iframe 若非独立 target，升级为 `WebContentsView`/`BrowserView`；护栏按模式区分
- **C（备选）**：Electron 内置 WXT 式 WebSocket bridge，复刻扩展协议

### 相关文件

- `apps/pc-client/electron/main.ts`、`electron/modules/webadmin-server.ts`、`src/components/WebEmbed.vue`
- `apps/web-admin/src/lib/webmcp-sdk/packages/webmcp-cli/src/browser.ts`

---

## 2026-11-23 任务状态复核说明

- **T-013 状态**：从"仅记录"升级为"根因已定位，待修复" —— 根因分两层：
  ① 浏览器靶子错（CDP 独立实例，对应 T-015）；② 页面工具上报断链（对应 T-014，是所有路径的共性前置）。
  原 T-013 验收口径（"agent 知道 3031 + 已登录 tab 导航 + 不新开实例"）调整为：
  **先由 T-014 让 agent 能直调页面工具（此时无需导航到 3031），T-015 再解决必须导航时的 PC 内嵌页靶子问题。**
- **本轮未改任何代码、未编译**。B 方案验证结论与根因已写入 `problem-analysis.md §7`、`research.md §7`、
  `review-vs-opentiny-official.md` 五、`spec.md §10`、`design.md §7`。

---

## 2026-11-23 T-014 实施记录与复测清单

### 改动范围（1 个文件）

`apps/web-admin/src/App.vue`：
1. 顶部 import 增加 `createMcpServer, getRegisteredToolsForBackend`（`@/mcp-servers`）
2. 新增 `reportFrontendTools()`：用 `loginSessionId` + localStorage token 直发 MCP `tools/register` 到 `MCP_URL`
3. onMounted 中 `initializePageTool()` 之后、`startToolExecutor()` 之前：
   - `await createMcpServer()`（填充 `registeredTools` Map，独立 try/catch）
   - `await reportFrontendTools()`（启动期上报一次，独立 try/catch）

### 为什么这样改（两个关键设计点）

- **顺序**：`createMcpServer()` 内的 `registerXxxTools(server)` → `server.registerTool` 重写版 → `registeredTools.set()`，
  必须在首次 `ensureSession()` 之前完成，否则 `getRegisteredToolsForBackend()` 返回空导致早退。
- **覆盖悬浮窗入口**：原 `tools/register` 只在 `useWebmcpChatRuntime.ensureSession()`（chat 页）里发，
  悬浮窗 `useTinyRobotChat` 没有该逻辑 → 无 chat 页权限用户（test1）永不触发。
  后端 `FrontendToolRegistry` 是全局单例（无 session 维度），故启动期上报一次即覆盖两个入口。

### 静态自查（已做，未构建）

- 两个 import 路径（App.vue 用 `@/mcp-servers`、useWebmcpChatRuntime 用相对路径）经真实路径核对指向同一模块 → ESM 单例，Map 同一份
- `getRegisteredToolsForBackend()` / `createMcpServer()` 均已从 mcp-servers/index.ts 导出
- 无残留动态 import；try/catch 解耦，上报失败不阻断其它初始化
- **未运行 `pnpm build:web`**（按约定由用户在独立 cmd 完成）

### 复测清单（用户人工执行）

1. `cd D:/UCT/projects/uctoo && pnpm build:web`，重启 web（runtime 无改动，无需重编）
2. 浏览器控制台应出现：
   - `[App] createMcpServer 完成，已注册前端业务工具: ['...', ...]`（非空数组）
   - `[App] tools/register 上报成功: N 个前端工具`（N>0）
3. 后端日志（`logs/agentskills-runtime-*.log`）应出现：
   - `Registered frontend tool to registry: <name>`（多条）
   - `tools/register completed: N tools registered`
   - 再次 `tools/list` 返回数 >75，且含 `query-entity-list` / `navigate_url` 等页面工具
4. 两账号（demo / test1）分别让 agent 用 WebMCP 查 entity 数据：
   - agent 应直接调用页面工具（如 `query-entity-list`），不再走 webmcp-cli / psql
   - **注意**：B 方案只解决"agent 有工具可调"；若 agent 仍需 `navigate_url` 到已登录页且走 CDP 独立浏览器，
     那是 T-015（PC 零插件 / CDP 靶子）范畴，不算 T-014 失败

### 闸口状态

- **T-014：已编码 + 静态自查通过，未构建、未实测** —— 待用户回传上述 1~4 证据后关闭。
- B 方案成立判据：上述第 2/3/4 项全满足（agent 工具清单出现页面工具并能直接调用）。
- 若第 2/3 项满足但 agent 仍新开浏览器 → B 方案本身成立，剩余问题归 T-015。
- 若第 2/3 项不满足 → 回查 createMcpServer 是否被 next-sdk connect 抛错阻断（已加独立 try 兜底，理论上不会发生）。

> **2026-11-23 第二轮实测后更新**：上述假设被证伪 —— 用户重编 web（dist 09:15，确认含 T-014 代码）
> 后 09:23 runtime 日志中 `tools/register` 仍 0 次。真因不是"connect 抛错没兜底"，
> 而是上报源选错（Map ≠ modelContext）+ 启动期未登录无重报 + 页面工具晚注册。
> T-014 关闭失败，转 T-016。证据见 `problem-analysis.md §8` / `research.md §8`。

---

## T-016: 以 `document.modelContext` 为上报源，重做启动/登录/工具变更三条上报时机

> 2026-11-23 新增并编码。T-014 实测失败后的修正任务。
> **这是 B 方案前置的真正修复**；✅ 已编码（仅 `App.vue`），待人工 `pnpm build:web` + 复测。

### 任务描述

T-014 的 `reportFrontendTools()` 只读 `mcp-servers/index.ts` 的 `registeredTools` Map，
且被 `await createMcpServer()` 挡在前面。实测 09:23 日志 `tools/register` 0 次，
agent 继续用 9222 独立 Chrome（`webmcp_operation_fail2.png` / `fail3.png`）。

### 改动范围（1 个文件）

`apps/web-admin/src/App.vue`：
1. 新增 `normalizeToolSchema()`：polyfill 的 inputSchema JSON 字符串先 parse；无 `type` 的 Zod 形状降级空 schema，避免把 `_def` 图写进 JSON-RPC body。
2. 新增 `collectReportableTools()`：先取 `getRegisteredToolsForBackend()`（补 route），再用 `document.modelContext.getTools()/listTools()` 按 name 覆盖（真正可执行源）。
3. 改写 `reportFrontendTools(reason)`：打印 reason / 工具数 / 来源 / sid 前 8 位；无 token 告警；打印 HTTP 状态与响应体前 300 字。
4. `onMounted`：启动期 `void reportFrontendTools('startup')` 不再 await；`createMcpServer()` 改为后台 `.then()` 补报；保留 `startToolExecutor()`。
5. `onMounted`：监听 modelContext 的 `toolschanged`（300ms 防抖）重报，覆盖 entity-table 等页面级工具晚注册。
6. `watch(userStore.username)`：登录态变化后 `void reportFrontendTools('login-change')`，覆盖启动期无 token。

### 验收标准（用户人工实测）

- [ ] 浏览器控制台出现 `[App] tools/register 开始上报(startup): N 个, 来源=mcp-servers.Map(…) + modelContext(…)`，N>0
- [ ] 控制台出现 `[App] tools/register 上报成功(…)`，无 401/400
- [ ] runtime 日志出现 `Registered frontend tool to registry: <name>` 与 `tools/register completed: N tools registered`
- [ ] `tools/list` 返回数 >75，含 `navigate_url` / `query-entity-list` / `page-agent-tool`
- [ ] agent 在已登录页面直接调用页面工具查询 link 含 open 的数据，不再新开 tab / 9222 实例

### 闸口状态

- **T-016：已实测通过并关闭**（2026-11-23 21:41 日志：2 次 `tools/register` 各 23 工具、`tools/list 97 tools`、agent 直调页面工具且不再新开浏览器）。

---

## T-017: 补 tool_call 下行桥，接通 `/events` → `tool-executor` → `/tool-result`

> T-016 关闭后发现新断点：agent 已能直接调用页面工具，但 4 次 `tool_call` 全部 120s 超时、
> 0 次 `/tool-result`。证据见 `problem-analysis.md §9` / `research.md §9`。

### 实现清单（已编码，未构建）

1. 新增 `apps/web-admin/src/webmcp/tool-call-bridge.ts`：
   `dispatchBackendToolCall()` 校验 callId/toolName、有界 Set 去重（1000）、
   `window.postMessage({type:'next-sdk:tool-call', callId, toolName, input: arguments, route})`。
2. `tool-executor.ts`：导出 `TOOL_CALL_MSG_TYPE` / `TOOL_RESPONSE_MSG_TYPE`，
   补"开始执行"与"回传结果"两条 console.info。
3. `useLrtEvent.ts`：每条 `/events` EventSource 增加 `tool_call` 监听并转交桥。
4. `eventStream.ts`：在 `lrtOnly` 过滤前处理 `tool_call` 并 `continue`，不影响 chat chunk 翻译。
5. `App.vue`：旧 `/sse` 的 `tool_call` 处理器改走同一桥，防双通道重复投递。

### 验收标准（用户人工实测）

- [ ] 控制台出现 `[tool-call-bridge] 收到后端 tool_call: {callId, toolName}`（每条工具调用一次）
- [ ] 紧接着出现 `[tool-executor] 开始执行前端工具` 与 `[tool-executor] 回传工具结果`
- [ ] runtime 日志出现 `WebMCP tool-result request received`、`Tool result handled: callId=...`
- [ ] 不再出现 `tool_call timed out`；agent 基于 entity 数据给出 link 含 open 的查询结果
- [ ] 全程不新开浏览器 tab / 9222 独立实例
- [ ] demo 与 test1 并发复测：各自的 `tool_call` 只被自己的页面执行（无串号）

### 闸口状态

- **T-017：已实测通过并关闭**（2026-11-23 23:50：21 次 `tool-result handled`、0 次新增 `tool_call timed out`；Edge/test1 通过 `query-entity-list` 拿到真实 entity 数据）。

---

## T-018: 页面工具晚注册重报 + crontab 工具契约 + 导航兜底

> 证据见 `problem-analysis.md §10` / `research.md §10` / `spec.md §13`。

### 实现清单（已编码，未构建）

1. `App.vue`：把工具变更监听从"主 context 的 `toolschanged`"改为
   "主 context 的 `toolchange` + `navigator.modelContextTesting` 的 `toolschanged`"，300ms 防抖；
   追加路由变化兜底重报；清理句柄移到 setup 顶层 `onBeforeUnmount`。
2. `crontab-table.vue`：`query-crontab-list` 支持 `name_contains`（`operator:'contains'`），
   等待 `handleFetch` 后返回行数据与 total；补 `tools` 元数据（title/description/inputSchema）。
3. `App.vue:navigate_url`：命中 notFound 时 `await flushRouter(router)` 后重试一次，
   返回实际落点路径，仍 404 时显式标注。
4. `uctoo-operator/SKILL.md`：补 v4 列表 URL 形状 `/api/v1/uctoo/<table>/<pageSize>/<page>`。

### 验收标准（用户人工实测）

- [ ] `tools/register` 清单出现 `query-crontab-list`（`tools/list` 数量 >97）
- [ ] 控制台重报 reason 出现 `toolchange` / `route-change`，不是只有 startup
- [ ] demo 管理员在 crontab 页问"任务名称包含 test"，agent 不再误判"页面/后端未生成"，能给出含 name/cron/status 的数据
- [ ] `navigate_url` 到 crontab 不再落 404；若仍 404，返回文本会明确标注
- [ ] Edge/test1 的 entity 查询回归通过，无串号

### 闸口状态

- **T-018：已实测通过并关闭**（2026-11-24）。用户重编 web（含本轮修复 + 路由 TDZ 修复）后复测：
  无论 Chrome 还是 Edge、无论管理员还是普通用户，均可正确通过 WebMCP 操作 web 应用，
  未再出现"页面工具不在清单 / 查不到数据 / 新开独立浏览器"现象。B 方案（agent 直调已登录页面工具）全链路闭环。
- 2026-11-24 同批修复了 web 白屏：`router/index → constant → 布局 → store → router` 循环依赖
  导致 `...constant` TDZ（`Cannot access 'constant' before initialization`）。
  `constant.ts` 与 `aibuilder.ts` 的布局组件改为异步组件断环；该修复是 T-018 能被实测的前置条件。
- 下一步候选：T-015（PC 零插件 WebMCP 集成）与 `agent-rbac-delegation-v1`（工程目录尚未创建，需先建 SDD）。
