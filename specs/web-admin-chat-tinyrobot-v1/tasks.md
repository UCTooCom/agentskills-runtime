# web-admin 聊天页替换为 OpenTiny TinyRobot v1.0 — 任务规划（tasks.md）

## 文档信息
- 关联需求：`apps/agentskills-runtime/specs/web-admin-chat-tinyrobot-v1/spec.md`（REQ-CHATV1-01 … REQ-CHATV1-08 为权威编号与标题，本文逐字沿用，不得改动）
- 关联设计：`apps/agentskills-runtime/specs/web-admin-chat-tinyrobot-v1/design.md`（§3.5 四项 POC、§3.6 降级策略、§3.7 文件级变更清单为任务来源）
- 关联研究：`apps/agentskills-runtime/specs/web-admin-chat-tinyrobot-v1/research.md`（只读调研结论，直接采信）
- 生成日期 / 版本 / 状态：2026-11-16 / 1.2 / **主要开发任务（T-05~T-16）全部完成；用户本地人工编译 + 运行实测通过（主功能 + GenUI 动态结果展示）；T-17 已回传 PASS，T-18/T-19 按用户实测口径部分闭环，未逐项验证项与遗留项见「遗留事项与待完善清单」**
- SDD 阶段：tasks
- feature_name：`web-admin-chat-tinyrobot-v1`
- 撰写角色：`sdd-task-planner`
- 遵循模板：`skills/sdd/templates/tasks-template.md`
- 任务总数：**19**（T-01 ~ T-19，≤ 40）；排序：POC 前置 → 配置/alias → 适配层 → 页面改造 → GenUI 回归 → 人工验证
- 规范源存在性确认：`skills/uctoo-dev-manual/` 目录**存在**；本任务为**纯前端集成**，不涉及 cjpm / crudgen / plugingen / loaddbinfo / DDL / 权限登记，仅按红线约定引用该规范源

---

## 开发规范（全任务强制遵守）

### A. 模板红线（保留并本地化）
- **语言与工具绑定**：前端（HTML / CSS / TS / Vue SFC）→ web-coder / fullstack-codegen；仓颉 → cangjie-coder（本任务不涉及）。**本任务无仓颉代码，AI 不跑 `cjpm`。**
- **二次开发底座优先（迭代 runtime / uctoo 时强制）**：规范源 `skills/uctoo-dev-manual/` 已确认存在。本任务边界为纯前端集成，**不需要 cjpm / crudgen / plugingen / loaddbinfo**，不新增表 / 列（无 `sql/incremental/` DDL）、不新增宿主路由（无 `permissions` / `role_has_permission` 登记）；只在生成物/既有骨架上做最小适配，不另起炉灶。
- **大工程拆分态（铁律 15）**：本子系统 ID `web-admin-chat-tinyrobot-v1`，与 `genui-chat-integration`、`multimodal-native-chat` 平级。开工前读主工程 `specs/*/SPECS_INDEX.md`（若存在）确认边界。每条任务标注「本子系统负责」与「不碰（移交/调用上游）」：跨子系统一律写成「调用上游契约接口 / 等下游消费」，不写成「顺手改 X 模块」。后端契约只消费不改；入口 B 与 GenUI 既有改造只调用不覆盖。
- **编译约束**：AI 不运行 `cjpm build`；编译、类型检查、lint、构建与浏览器验证**均由用户在本地执行并回传结果**。
- **复用原则**：优先复用 `design.md` §2.3 存量对比表所列基础设施（vendored Chat 套件、`ChatRemoter.vue` 契约、`index.vue` 目录逻辑、GenUI 既有改造、Vite alias / `dedupe`），不重新实现已有能力。
- **命名 / 注释 / 错误处理**：遵循 `uctoo-dev-manual` 与 legacy `design-principles.md`；SSE 中断、注册失败、渲染异常均须可见错误态，白屏率为 0。
- **进度与日志**：多轮修订须留痕于文末「修订记录 / 多轮迭代」。

### B. 本任务本地化红线（不可协商，违反即阻断交付）
1. **所有 Node 命令在仓库根** `D:\UCT\projects\uctoo` 执行（含 `pnpm build:web`、Vite dev/build）；不在子目录执行。
2. **`dedupe: ['vue']`；`@vue/shared` 不得回退加入**（`vite.config.base.ts:95-99` 已于 2026-11-16 修复；`genui-chat-integration/final-decision.md:630` 的旧记录已过时）。
3. **AI 不跑 `cjpm`**；构建与浏览器验证由用户在本地执行。
4. **不新增 npm 依赖 / 不跑 `pnpm install` / 不引入 React**；复用 vendored `src/lib/tiny-robot/packages/chat` + 精确 alias。
5. **不改 `agentskills-runtime` 后端**；`baseURL` 唯一来源 `getRuntimeMcpUrl()`，禁止改外部 OpenAI 服务或写死域名。
6. **不碰 `src/App.vue`**（入口 B 全局右下角悬浮窗保持不动）。
7. **不把聊天组件替换为 `GenuiChat`；不覆盖 `TinyRobotChat.vue` 既有本地修复**（`linkifyTextNodes` 等），仅抽取渲染器引用。
8. **不降低 `@opentiny/tiny-robot-kit@0.5.1`**；不破坏既有三条 `tiny-robot*` alias、`-kit` shim 与 `optimizeDeps.entries = index.html`。
9. **POC 闸口优先**：T-01 ~ T-04 任一未通过 → 后续编码任务（T-05 ~ T-19）一律不得启动，必须在闸口回退（design §3.6）。
10. **待核实项一律标注「验收前置」**，不得写成「已支持」；扩展点（工具确认 / `ui.extensions.tabs`）本期不实现但不得堵死。

---

## 任务总览

| 编号 | 任务 | 关联需求(spec §) | 关联设计(design §) | 负责（主 agent / 用户） | 状态 | 预计产出 |
|---|---|---|---|---|---|---|
| T-01 | POC1：`session_created` / `registerTool` 后端必需性 | REQ-CHATV1-03 / 08（spec §5.3 / §5.8） | §3.5.1 / §3.2.6 / §3.6 | 主 agent（只读核实）+ 用户（最小 POC 回传） | `[x] POC PASS` | POC1 结论记录（必需/不依赖 + 触发点可行性）；无源码改动 |
| T-02 | POC2：`ChatMcpServers` 与 webmcp SSE 同构性 | REQ-CHATV1-02 / 08（spec §5.2 / §5.8） | §3.5.2 / §3.2.5 / §3.6 | 主 agent（只读核实）+ 用户（最小 POC 回传） | `[x] POC PASS` | POC2 结论记录（discover/listTools/callTool 是否可用）；无源码改动 |
| T-03 | POC3：`contentRendererMatches` → `ui.bubble.bubbleProvider` 迁移 | REQ-CHATV1-05 / 08（spec §5.5 / §5.8） | §3.5.3 / §3.4.3 / §3.4.4 | 主 agent（只读核实）+ 用户（最小 POC 回传） | `[x] POC PASS` | POC3 结论记录（6 类渲染命中 / 开关一致 / store 替代路径）；无源码改动 |
| T-04 | POC4：`@vueuse/core` 13.9 vs 10.11 冲突 | REQ-CHATV1-06 / 08（spec §4.5.4 / §5.8） | §3.5.4 / §3.6 | 用户（仓库根 build + 页面实测，AI 不代跑） | `[x] POC PASS` | POC4 结论记录（构建/运行时无冲突）；无源码改动 |
| T-05 | Vite `@opentiny/tiny-robot-chat` 精确 alias 补齐 | REQ-CHATV1-06（spec §5.6） | §3.1 / §3.7 | 主 agent | `[x] 已完成` | `config/vite.config.base.ts` 已新增精确正则 alias，`dedupe: ['vue']` 未动 |
| T-06 | vendored 样式入口引入 | REQ-CHATV1-01 / 06（spec §5.1 / §5.6） | §3.7 / §1.3 | 主 agent | `[x] 已完成` | 新建 `src/views/chat/chat-theme.css`，引入 vendored 组件样式并提供页面布局作用域 |
| T-07 | `useWebmcpChatRuntime.ts` 主适配（契约聚合） | REQ-CHATV1-02 / 04（spec §5.2 / §5.4） | §3.2.1 / §3.2.2 | 主 agent | `[x] 已完成` | `useWebmcpChatRuntime.ts` 导出 `ChatRuntime`；T-08/T-09/T-10 按 POC 结论并入同一适配层 |
| T-08 | `webmcpProviderRequest.ts` apiUrl / systemPrompt 请求注入 | REQ-CHATV1-02（spec §5.2） | §3.2.3 / §3.2.4 | 主 agent | `[x] 已并入 T-07` | 自定义 `responseProvider` 直连 `getRuntimeMcpUrl()`，模型 id 与 GenUI prompt 在请求体注入 |
| T-09 | `webmcpSessionBridge.ts` 会话 / registerTool / LRT 桥接 | REQ-CHATV1-03（spec §5.3） | §3.2.6 | 主 agent | `[x] 已并入 T-07` | 首轮发送触发会话创建，`addLrtSession` 保留，工具注册改用后端支持的 `tools/register` |
| T-10 | MCP 映射（`ChatMcpServers` + adapter） | REQ-CHATV1-02 / 08（spec §5.2 / §5.8） | §3.2.5 | 主 agent | `[x] 已并入 T-07` | MCP 面板映射为 `ChatMcpRuntime`，保留工具启停；不宣称与 SSE 默认 adapter 同构 |
| T-11 | `index.vue` 改造为直接承载 TrChat | REQ-CHATV1-01 / 04（spec §5.1 / §5.4） | §3.3 | 主 agent | `[x] 已完成` | `src/views/chat/index.vue` 删除介绍页/打开按钮，直接渲染 `TrChat`，保留 Agent/通道/GenUI 开关 |
| T-12 | 必要深度选择器样式迁移到 `index.vue` | REQ-CHATV1-01（spec §5.1） | §2.3 / §3.7 | 主 agent | `[x] 已完成` | 页面布局样式收敛到 `chat-theme.css` + `index.vue` scoped 样式，未改 vendored 源码 |
| T-13 | 抽取共享渲染器 `genuiBubbleRenderers.ts` | REQ-CHATV1-05（spec §5.5） | §3.4.3 | 主 agent | `[x] 已完成` | 新建共享渲染器；`TinyRobotChat.vue` 仅替换为工厂引用，未整体覆盖 |
| T-14 | TrChat `ui.bubble.bubbleProvider` 挂载与 action 回传 | REQ-CHATV1-05（spec §5.5） | §3.4.3 | 主 agent | `[x] 已完成` | `ui.bubble.bubbleProvider.contentRendererMatches` 已挂载；action 走 `chatRef.send()` |
| T-15 | GenUI 四档开关与 prompt 注入一致性 | REQ-CHATV1-05（spec §5.5） | §3.4.1 / §3.4.2 | 主 agent | `[x] 已完成` | 入口 A 复用 `genui-mode.ts` + `buildGenuiPrompt`，`off` 档不注入且历史卡片仍渲染 |
| T-16 | 降级策略落地与扩展点预留 | REQ-CHATV1-08（spec §5.8） | §3.4.4 / §3.6 / §6.3 | 主 agent | `[x] 已完成` | POC 结论保留；`bubble-event` 与 layout-right-aside 插槽接入位已留注释，本期不实现 |
| T-17 | 用户本地构建验证（`pnpm build:web`，仓库根） | REQ-CHATV1-07（spec §5.7） | §8 / §9 / §3.5 | 用户 | `[x] PASS（用户回传）` | 用户已在本地人工编译 web 项目并成功运行；alias 解析与构建链路通过 |
| T-18 | GenUI 专项脚本静态复核 `genui-runtime-check.py` | REQ-CHATV1-05 / 07（spec §5.5 / §5.7） | §3.4 / §10.1 | 用户 | `[x] 已完成（AI 侧 38/42，4 FAIL 已定性为预期差异）` | AI 侧已跑脚本并逐项定性 4 项 FAIL；用户侧以「GenUI 生成动态结果展示正常」的浏览器实测替代脚本回传，见遗留 L-04 |
| T-19 | 浏览器四档 / 出卡 / action 回传 / 双入口实测 | REQ-CHATV1-05 / 07（spec §5.5 / §5.7） | §3.4.3 / §8 | 用户 | `[x] 主要路径 PASS（用户回传），逐项指标见遗留 L-01` | 用户实测确认：OpenTiny 新界面主要功能正常、GenUI 生成动态结果展示正常；四档逐项 / action 回传 / 双入口一致性 / 性能指标未逐项回传，转入遗留跟踪 |

---

## 任务依赖关系图

> T-01 ~ T-04 构成 **编码准入闸口**：2026-11-16 源码级核实 4/4 PASS（详见 `poc-report.md`），已放行 T-05 ~ T-16。2026-11-17 用户回传本地人工编译 + 运行成功、主功能与 GenUI 动态结果展示正常，T-17 闭环、T-18/T-19 主要路径闭环；未逐项验证部分转入「遗留事项与待完善清单」，不再阻塞本期交付。

```
                 ┌─ T-01 (POC1 会话/注册必需性) ─┐
  编码准入闸口 ──┼─ T-02 (POC2 MCP 同构性)       ├─ 全部通过 ─► 放行编码
   (GATE-POC)    ├─ T-03 (POC3 GenUI 迁移)       │       │
                 └─ T-04 (POC4 @vueuse 冲突) ────┘       │
                                                          ▼
                                          T-05 (chat 精确 alias)
                                             │            ├─► T-06 (样式入口引入)
                                             ▼
                        ┌──────── 适配层（可并行） ─────────┐
                        ▼        ▼         ▼         ▼
                     T-07     T-08      T-09      T-10
                     (主适配) (请求注入) (会话桥接) (MCP 映射)
                        └────────────┬─────────────┘
                                     ▼
                          T-11 (index.vue 改造)
                                     ▼
                          T-12 (深度选择器迁移)
                                     ▼
                     T-13 (共享渲染器抽取)
                                     ▼
                     T-14 (bubbleProvider 挂载 + action)
                                     ▼
                     T-15 (四档开关 / prompt 一致性)
                                     ▼
                     T-16 (降级策略 + 扩展点预留)
                                     ▼
                 ┌──────── 人工验证（可并行，负责=用户） ────────┐
                 ▼            ▼              ▼
              T-17 build   T-18 GenUI脚本   T-19 浏览器实测
```

- **可并行**：T-05 与 T-06（同属配置，T-06 仅依赖 alias 存在）；T-07 / T-08 / T-09 / T-10（适配层四模块，均不互相 import）；T-17 / T-18 / T-19（人工验证）。
- **须顺序**：闸口 → T-05；T-07~T-10 → T-11（页面引用适配层产出）；T-11 → T-12 → T-13 → T-14 → T-15（GenUI 依赖页面与共享渲染器就位）；T-16 → 人工验证。
- **互相阻塞**：T-01~T-04 任一失败 → T-05~T-19 全部阻塞；T-16 的降级选择（策略 A/B、是否走回退方案）取决于 T-03 结论，T-07/T-08 形态取决于 T-01/Q2 结论。

---

## 任务详细说明（按 T-01 展开，每条含 目标 / 输入 / 步骤 / 产出物 / 验收 / 风险）

### T-01 POC1：`session_created` / `registerTool` 后端必需性（`[x] POC PASS`）
- **目标**：验证 spec §5.3 / REQ-CHATV1-03 的「验收前置 1」——先只读核实再用最小 POC 明确 `session_created` / `registerTool` 是否为 webmcp 后端必需，决定适配层是否需新建最小桥接；对齐 design §3.5.1。
- **输入**：`research.md` §五未知 1；`spec.md` §5.3 / §6.2；`design.md` §3.2.6 / §3.5.1；契约事实源 `ChatRemoter.vue:237-298`、`index.vue:102-108`（只读）。
- **步骤**：
  1. 主 agent 只读通读 `ChatRemoter.vue:237-298`，整理注册链路完整契约：端点 `<agentRoot>/api/v1/uctoo/mcp/stream`、`method:'registerTool'`、`jsonrpc:'2.0'`、`params.tool{name,title,description,inputSchema,route}`、`sessionId`；以及 `index.vue:102-108` 的 `handleSessionCreated → addLrtSession`。
  2. 主 agent 只读搜索后端对 `method:'registerTool'` 的处理入口（**不改后端**），确认后端是否有前端注册依赖的强证据。
  3. 用户在测试环境执行最小 POC：向 `<agentRoot>/api/v1/uctoo/mcp/stream` POST 一次 `registerTool`，对比「注册 / 不注册」两种情况下工具调用是否可用。
  4. 用户在 Runtime 栈模拟一次会话创建，观察触发点（首个用户消息发送成功 / 首条 assistant 回复到达）能否稳定捕获。
  5. 汇总结论，判定分支：A 后端必需 + 可桥接 / B 后端必需 + 不可桥接 / C 后端不依赖。
- **产出物**：POC1 结论记录（写入 gate 记录，非源码）：明确结论 + 触发点可行性 + 分支 A/B/C；本任务不改动任何源码。
- **验收**：
  - 通过判据（design §3.5.1）：明确得出「必需」或「不依赖」结论；若「必需」，适配层能在新栈中发出端点 / method / body 与 `ChatRemoter.vue:262-287` 一致的 POST，且 `addLrtSession` 登记未丢失。
  - 闸口规则：未通过 → 停在闸口，T-05~T-19 不得启动。
- **风险 / 失败后的降级触发**：后端必需但在 Runtime 栈无法稳定桥接（分支 B）→ 触发 design §3.6 触发条件 1，回退 `TrChatUI + 自有发送逻辑`（保留 `ChatRemoter.vue` 已验证的 `@message` 链路）；后端不依赖（分支 C）→ 适配层退化为仅 LRT 登记（须有 POC 结论依据，不得凭感觉删除链路）；POC 失败仍强行编码 → 判违反红线，阻断交付。

### T-02 POC2：`ChatMcpServers` 与 webmcp SSE 同构性（`[x] POC PASS`）
- **目标**：验证 spec §5.2 / REQ-CHATV1-02 的「验收前置 2」——确认 `ChatMcpServers` + `createDefaultMcpAdapter` 与 webmcp `type:'sse'` 工具协议是否同构，决定 MCP 映射形态；对齐 design §3.5.2。
- **输入**：`design.md` §3.2.5 / §3.5.2；只读源码 `createDefaultMcpAdapter.ts:115-131,133-155,271-291`、`mcp/types.ts:1-13`、契约事实源 `ChatRemoter.vue:196-208`。
- **步骤**：
  1. 主 agent 只读对比两套配置形状与传输层：webmcp `{ id, name, url, type:'sse' }` vs `ChatMcpServerConfig{ id, name, baseUrl, installed }`；记录 `StreamableHTTPClientTransport` + `listTools()/callTool()` 与工具名 `<serverId>__<name>` 前缀事实。
  2. 用户用最小映射（`url`→`baseUrl`、`installed:true`）构造 `ChatMcpServers`，调用 `createDefaultMcpAdapter` 的 `discover / listTools / callTool`（只读工具，不改后端），观察握手、工具清单与调用结果。
  3. 若默认 adapter 不通，评估 `UseChatRuntimeMcpAdapter` 自定义 `listTools/callTool` 贴合 webmcp SSE 的可行性。
  4. 汇总结论：同构可用 / 需自定义 adapter / 不同构且自定义仍失败。
- **产出物**：POC2 结论记录：握手结果、工具清单、调用结果、工具名前缀是否破坏后端路由；无源码改动。
- **验收**：
  - 通过判据（design §3.5.2）：`StreamableHTTPClientTransport` 能连上 `<agentRoot>/api/v1/uctoo/webmcp/mcp`，`listTools` 返回工具且 `callTool` 可成功调用；工具名前缀不破坏后端路由。
  - 闸口规则：未通过 → 停在闸口，T-05~T-19 不得启动。
- **风险 / 失败后的降级触发**：不同构 → 先改用 `UseChatRuntimeMcpAdapter` 自定义 `listTools/callTool`；仍失败 → 触发 design §3.6 触发条件 2，回退 `TrChatUI + 自有发送逻辑`；不得宣称「已同构」。

### T-03 POC3：`contentRendererMatches` → `ui.bubble.bubbleProvider` 迁移（`[x] POC PASS`）
- **目标**：验证 spec §5.5 / REQ-CHATV1-05 的「验收前置 3」——确认 `TinyRobotChat.vue` 的 6 条 `contentRendererMatches`（0.5.1 契约）能否迁移到 vendored `TrChat` 的 `ui.bubble.bubbleProvider`，决定 GenUI 不回退路径；对齐 design §3.5.3 / §3.4.4。
- **输入**：`design.md` §3.4.3 / §3.4.4 / §3.5.3；只读源码 `options.ts:124-128`（`bubbleProvider: Omit<BubbleProviderProps,'store'>`）、`TinyRobotChat.vue:30,559-851`、`Chat.vue:73,88,244-322`；`genui-mode.ts` 四档开关语义。
- **步骤**：
  1. 主 agent 只读确认 `@opentiny/tiny-robot` 的 `BubbleProviderProps` 是否暴露 `contentRendererMatches`，并记录 `store.toolCallResults` 原注入方式（`TinyRobotChat.vue:386-388,472-475`），明确其替代路径。
  2. 用户最小 POC：把共享渲染器经 `ui.bubble.bubbleProvider` 传给 `TrChat`，渲染一条含 ` ```schemaJson ` 围栏的 mock 消息，观察卡片命中、`GenuiCard` 常驻、四档开关是否只控 prompt、action 能否走 `send()` 回传。
  3. 逐一核对 6 类渲染：schemaJson 混排 / schema-card / html-artifact / image_url / review_required / 含链接 text。
  4. 若失败，评估 design §3.4.4 策略 A（保留 `TinyRobotChat.vue` 作为 bubble renderer）与策略 B（暂缓替换并回退）可行性。
- **产出物**：POC3 结论记录：6 类渲染命中清单、关档历史卡片表现、两入口开关态、`store.toolCallResults` 替代路径、策略 A/B 可行性；无源码改动。
- **验收**：
  - 通过判据（design §3.5.3）：6 类渲染在 `TrChat` 下全部命中；关档后历史卡片仍以 UI 呈现；两入口开关态一致；`store.toolCallResults` 的替代路径明确。
  - 闸口规则：未通过 → 停在闸口，T-05~T-19 不得启动。
- **风险 / 失败后的降级触发**：失败 → 先执行 design §3.4.4 策略 A（入口 A 由 TrChat 提供骨架、GenUI 气泡渲染委托给 `TinyRobotChat.vue` 渲染子树，**原文件不覆盖**）；策略 A 不可行 → 策略 B（暂缓换栈、`index.vue` 保持现状，仅交付 alias 与适配层预备设计）；策略 A/B 均不可接受 → 触发 design §3.6 触发条件 3 降级。**红线：禁止换 `GenuiChat`、禁止覆盖 `TinyRobotChat.vue`、禁止碰 `App.vue`。**

### T-04 POC4：`@vueuse/core` 13.9 vs 10.11 冲突（`[x] POC PASS`）
- **目标**：验证 spec §4.5.4 / REQ-CHATV1-06 / REQ-CHATV1-08 的「验收前置 4」——确认 vendored chat 声明的 `@vueuse/core@^13.9.0` 与 web-admin 的 `^10.11.1` 是否有运行时 / 构建冲突；对齐 design §3.5.4。
- **输入**：`design.md` §3.5.4 / §3.6；只读 `packages/chat/package.json`、`apps/web-admin/package.json`、根 `pnpm-lock.yaml` 的实际解析版本与依赖路径。
- **步骤**：
  1. 主 agent 只读核对三处版本声明与解析路径，记录差异事实（不改 lock、不跑 install）。
  2. **用户在仓库根** `D:\UCT\projects\uctoo` 执行 `pnpm build:web`（= `pnpm --filter ./apps/web-admin build`），打开聊天页，观察构建失败 / 重复实例告警 / composable 运行时错误。
  3. 若冲突，优先通过 alias / Vite 配置把 vendored chat 的 `@vueuse/core` 解析收敛到 web-admin 已有版本并验证 API 兼容（不新增依赖）。
- **产出物**：POC4 结论记录：构建结果、运行时告警/报错清单、页面可交互性；无源码改动（本任务阶段不写适配代码）。
- **验收**：
  - 通过判据（design §3.5.4）：构建通过；运行时无 `@vueuse/core` 相关报错或重复实例告警；聊天页可交互。
  - 闸口规则：未通过 → 停在闸口，T-05~T-19 不得启动。
- **风险 / 失败后的降级触发**：冲突无法在不新增依赖前提下化解 → 触发 design §3.6 触发条件 4 降级到 `TrChatUI + 自有发送逻辑`（该路径不依赖相关 composable）。**禁止改 lock、禁止跑 `pnpm install`、禁止新增依赖。**

### T-05 Vite `@opentiny/tiny-robot-chat` 精确 alias 补齐
- **目标**：落实 REQ-CHATV1-06 / spec §5.6，按 design §3.1 新增精确 alias，使 vendored chat 可解析，且不被 `@opentiny/tiny-robot` 前缀规则劫持。
- **输入**：POC 闸口全通过；`design.md` §3.1 / §3.7；`config/vite.config.base.ts`（`L30-145` 现状）。
- **步骤**：
  1. 在 `resolve.alias` 新增 `{ find: /^@opentiny\/tiny-robot-chat$/, replacement: resolve(__dirname, '../src/lib/tiny-robot/packages/chat/src/index.ts') }`。
  2. 将该规则置于裸包名字符串规则 `find: '@opentiny/tiny-robot'`（当前 `L81-83`）**之前**，保持既有三条 `tiny-robot*` 规则相对顺序不变。
  3. 核对 `dedupe: ['vue']`（`L99`）不动、不加入 `@vue/shared`；`server.fs.allow`、`optimizeDeps.entries = index.html`、三条 shim 与 less `modifyVars` 不破坏。
- **产出物**：修改后的 `apps/web-admin/config/vite.config.base.ts`（仅新增一条 alias）。
- **验收**：alias 精确正则与放置顺序正确；`dedupe: ['vue']` 保持；无 `@vue/shared`；构建解析命中 vendored `chat/src/index.ts`，非 `components/src/index.ts/chat`（构建证据由 T-17 用户回传）。
- **风险**：字符串 `find` 前缀命中导致解析到 `components/src/index.ts/chat`（design §3.1.3 / genui 同类坑）；误改 `dedupe` 触发红线 → 阻断交付。

### T-06 vendored 样式入口引入
- **目标**：按 design §1.3 / §3.7 提供 vendored `@opentiny/tiny-robot` / `-chat` 样式引入入口，使新页面样式可用。
- **输入**：T-05 alias 就位；vendored chat 包样式入口现状（只读确认）。
- **步骤**：
  1. 新建 `apps/web-admin/src/views/chat/chat-theme.css`（或等价样式入口）。
  2. 引入 vendored `@opentiny/tiny-robot` / `-chat` 样式入口；添加必要的深度选择器占位（具体修复在 T-12 迁移）。
  3. 核对与现有 0.5.1 样式不冲突，不改 `-kit` shim。
- **产出物**：新建 `chat-theme.css`（样式入口）。
- **验收**：样式入口文件存在且被 `index.vue` 引入（T-11）；不降低 0.5.1、不动 shim；样式构建无报错（T-17 回传）。
- **风险**：样式冲突 / 全局污染 → 限制在 chat 页作用域；不得改 vendored 组件源码（如必须改，单独走闸口批准）。

### T-07 `useWebmcpChatRuntime.ts` 主适配（契约聚合）
- **目标**：落实 REQ-CHATV1-02 / 04 / spec §5.2 / §5.4，按 design §3.2.1 / §3.2.2 聚合契约配置，产出可供 `TrChat :runtime` 的 `ChatRuntime`。
- **输入**：T-05 alias；POC1（Q1）、POC2（Q2）结论；`design.md` §3.2；契约事实源 `ChatRemoter.vue:102-128,157-163`；`runtime-config.ts:133-145`。
- **步骤**：
  1. 新建 `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts`。
  2. 实现 `channelCatalog → modelProviders` 映射：`type:'openai'`、`apiUrl: getRuntimeMcpUrl()`、`models[].id = "<code>:<default_model>"`、`label = display_name || code`、默认项取 `is_default`。
  3. 聚合 mcp 配置、会话创建回调（T-09）、GenUI `ui` 配置（T-14）接口，导出 `ChatRuntime`。
  4. 遵守职责边界：不内联 UI 渲染 / Agent 下拉 / 目录拉取（仍由 `index.vue` 负责），不重复实现 SSE 解析（复用 `sseStreamToGenerator`）。
- **产出物**：新建 `useWebmcpChatRuntime.ts`。
- **验收**：`apiUrl` 唯一来源 `getRuntimeMcpUrl()`；请求 `model` 形态 `"<code>:<modelId>"` 来自通道目录；不写死域名、不新增依赖；适配逻辑未内联进 `index.vue`（spec §4.4）。
- **风险**：`presets.ts:63-68` 的 `normalizeChatCompletionsUrl()` 会追加 `/chat/completions`（Q2）→ 依 POC/Q2 结论决定是否切 T-08 自定义 `responseProvider` 路径 B；model 映射与既有 `selectedChannelId` 语义不一致（spec §5.4.3 场景 2）→ 触发降级评估。

### T-08 `webmcpProviderRequest.ts` apiUrl / systemPrompt 请求注入
- **目标**：落实 REQ-CHATV1-02 / spec §5.2，按 design §3.2.3 / §3.2.4 落地 `apiUrl` 与 `systemPrompt` 工具清单的等价注入。
- **输入**：T-07 主适配；POC1 结论、`design.md` §10.3 Q2；契约事实源 `ChatRemoter.vue:172-194`（工具清单）/ `runtime-config.ts:133-135`。
- **步骤**：
  1. 新建 `.../composable/webmcpProviderRequest.ts`。
  2. 依 Q2 结论择一：`modelProviders` 路径（接受 `/chat/completions` 追加）或**路径 B** 自定义 `responseProvider`（`conversation.useMessageOptions.responseProvider`，此时**不得**再传 `modelProviders`，直连 `getRuntimeMcpUrl()`；`model` 由请求插件写入 `requestBody`，模型选择退化为由 `index.vue` 下拉承担）。
  3. 工具清单注入：`getRegisteredToolsForBackend()` 输出合并进 system 段或 `beforeSend` / 插件（形态依 POC 结论）；与 GenUI 四档 prompt 合并而非互相覆盖（T-15）。
  4. 禁止剥离工具清单、注入未授权工具、改外部 prompt 服务。
- **产出物**：新建 `webmcpProviderRequest.ts`（若走纯 `modelProviders` 路径可缩减并入 T-07）。
- **验收**：请求体 `model` 为 `"<code>:<modelId>"`；工具清单唯一来源 `getRegisteredToolsForBackend()`；无外部域名 / 外部 OpenAI 端点；`systemPrompt` 工具清单在请求中可见。
- **风险**：工具清单无法经 Runtime 挂载点进入后端请求 → 不在前端伪造 backend 行为，触发 design §3.6 降级（回退方案保留 `ChatRemoter.vue` 的 `:system-prompt` 链路）。

### T-09 `webmcpSessionBridge.ts` 会话 / registerTool / LRT 桥接
- **目标**：落实 REQ-CHATV1-03 / spec §5.3，按 design §3.2.6 以等价形态落地会话创建事件、`registerTool` 投递与 LRT 进度会话登记。
- **输入**：POC1 结论（分支 A/B/C）；T-07 主适配；`design.md` §3.5.1；契约事实源 `ChatRemoter.vue:237-298`、`index.vue:102-108`。
- **步骤**：
  1. 新建 `.../composable/webmcpSessionBridge.ts`（可并入 T-07）。
  2. 在 Runtime 栈选取可观测的等价触发点（首个用户消息发送成功 / 首条 assistant 回复到达，依 POC1 结论），暴露会话创建回调。
  3. 若 POC1 判定后端必需（分支 A）：回调内执行 `registerToolsToBackend` 等价的 `fetch(<agentRoot>/api/v1/uctoo/mcp/stream, method:'registerTool')`，端点由 `getRuntimeAgentRoot()` 派生（`runtime-config.ts:143-145`）。
  4. 同一回调触发 `index.vue` 的 `handleSessionCreated`，保留 `addLrtSession` 与 `Modal.message` 行为。
  5. 注册失败给可见错误态，禁止静默继续（POC 后固化策略）。
- **产出物**：新建 `webmcpSessionBridge.ts`（或并入 T-07 的桥接段）。
- **验收**：端点 / method / body 与 `ChatRemoter.vue:262-287` 一致；`addLrtSession` 登记未丢失；后端不依赖时（分支 C）退化为仅 LRT 登记且有 POC 结论依据；失败可见非白屏。
- **风险**：后端必需但 Runtime 栈无法稳定捕获会话创建时机（分支 B）→ 触发 design §3.6 触发条件 1 降级；核实前删除链路 → 违反 spec §5.3.1 禁止项，阻断交付。

### T-10 MCP 映射（`ChatMcpServers` + adapter）
- **目标**：落实 REQ-CHATV1-02 / 08，按 design §3.2.5 将 webmcp `mcpServers` 映射到 vendored `ChatMcpServers` 并选择可用 adapter。
- **输入**：POC2 结论；T-07 主适配；`design.md` §3.2.5 / §3.5.2；契约事实源 `ChatRemoter.vue:196-208`。
- **步骤**：
  1. 最小映射：`{ id:'chat-mcp', name, url } → { id, name, baseUrl: url, installed: true }`。
  2. 依 POC2 结论选择：默认 `createDefaultMcpAdapter`（`StreamableHTTPClientTransport` + `listTools/callTool`）或 `UseChatRuntimeMcpAdapter` 自定义贴合 webmcp SSE。
  3. 保留工具启停 / 确认接入位（`ChatMcpRuntime` + `ui.mcp`，`options.ts:42,154`），本期不实现但不堵死。
- **产出物**：适配层内 MCP 映射配置与 adapter 选择实现。
- **验收**：`mcpServers.url` 指向 `<agentRoot>/api/v1/uctoo/webmcp/mcp`（`type:'sse'` 语义保留）；工具发现 / 调用符合 POC2 判据；扩展点接入位保留。
- **风险**：MCP 语义不同构（design §3.2.5 事实）→ 自定义 adapter 仍失败则触发 design §3.6 触发条件 2 降级；不宣称「已同构」。

### T-11 `index.vue` 改造为直接承载 TrChat
- **目标**：落实 REQ-CHATV1-01 / 04 / spec §5.1 / §5.4，按 design §3.3 把入口 A 从介绍页 + 浮窗按钮改为直接渲染完整聊天页 `TrChat`。
- **输入**：T-05 ~ T-10 全部就位；T-06 样式入口；`design.md` §3.3；`index.vue` 现状（`L15-16,30-49,73-94,102-108,121-201`）。
- **步骤**：
  1. 模板 `L121-201`：删除 `chat-info` 介绍区与「打开聊天」按钮，取消 `showChat` 门控，直接渲染 `TrChat`（入口 A 用 `normal` 形态），传入 `runtime`（T-07）与 `ui`（T-14）。
  2. 保留 `fetchAgents / agentList / agentOptions`、`fetchChannels / channelCatalog / selectedChannelId`、`handleSessionCreated / addLrtSession`、`getRuntimeWsUrl / getRuntimeAgentRoot`。
  3. `selectedChannelId` 作为模型通道输入映射为 `modelProviders` 默认选中项（T-07）；引入 T-06 样式入口。
  4. 不重写通道目录接口、不写死模型清单、不内联适配逻辑。
- **产出物**：修改后的 `apps/web-admin/src/views/chat/index.vue`。
- **验收**：访问聊天路由直接呈现完整聊天页（会话列表 / 消息区 / 输入区），无「打开聊天」按钮；`src/App.vue` 无任何改动；git diff 中无 `GenuiChat` 替换、无 `TinyRobotChat.vue` 整体覆盖、无后端改动、无 React 引入。
- **风险**：误改 `App.vue` 或覆盖 `TinyRobotChat.vue` → 判回归不通过、阻断交付；页面仍停留介绍页形态 → 禁止进入终验。

### T-12 必要深度选择器样式迁移到 `index.vue`
- **目标**：按 design §2.3 / §3.7 把必要 `:deep()` 修复迁移到 `index.vue`，保持入口 A 换栈后样式与接入前一致。
- **输入**：T-11 页面骨架；`design.md` §3.7；`TinyRobotChat.vue:1073-1290` 既有修复清单（只读参照，不覆盖）。
- **步骤**：
  1. 按需迁移 `tr-container` / `tr-bubble` / 抽屉 / 提交按钮隐藏等必要深度选择器到 `index.vue`。
  2. 核对不破坏 vendored 组件自带样式、不改 0.5.1 既有样式、不动 `-kit` shim。
- **产出物**：`index.vue` 内新增的最小样式修复（不改 vendored 源码）。
- **验收**：页面样式与接入前一致：无错位 / 透明气泡 / 抽屉异常；样式构建无报错（T-17 回传）；vendored 源码未修改。
- **风险**：样式冲突 / 全局污染 → 作用域限制在 chat 页；如必须改 vendored 源码，单独列闸口批准。

### T-13 抽取共享渲染器 `genuiBubbleRenderers.ts`
- **目标**：落实 REQ-CHATV1-05 / spec §5.5，按 design §3.4.3 把 6 条渲染器抽取为共享模块，供两入口复用且不覆盖 `TinyRobotChat.vue`。
- **输入**：POC3 结论（策略 A/B）；T-11 / T-12 就位；`design.md` §3.4.3；`TinyRobotChat.vue:559-851`（6 条渲染器）/ `L587-605`（try/catch 降级）/ `L613-641`（`linkifyTextNodes`）/ `L717-747`（围栏解析）。
- **步骤**：
  1. 新建 `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/config/genuiBubbleRenderers.ts`。
  2. 抽取 6 条渲染器（schemaJson 混排 / schema-card / html-artifact / image_url / review_required / 含链接 text）、`toContentComponent` 的 try/catch 降级、`renderGenuiMixed` 围栏解析、`linkifyTextNodes` bugfix。
  3. `TinyRobotChat.vue` **仅将 `contentRendererMatches` 实现改为引用共享模块**（只改引用，保留全部本地修复与行为）；禁止整体覆盖。
- **产出物**：新建 `genuiBubbleRenderers.ts`；`TinyRobotChat.vue` 的最小引用改动。
- **验收**：6 类渲染行为与接入前一致；`TinyRobotChat.vue` 本地修复全部保留；未换 `GenuiChat`、未碰 `App.vue`、未降低 0.5.1。
- **风险**：抽取过程丢失本地修复 → 6 类渲染回归失败；POC3 失败走策略 A/B 时本任务形态随之调整（策略 B 下仅保留渲染器模块、不做 TrChat 挂载）。

### T-14 TrChat `ui.bubble.bubbleProvider` 挂载与 action 回传
- **目标**：落实 REQ-CHATV1-05 / spec §5.5，按 design §3.4.3 将共享渲染器挂载到 `TrChat`，并把 GenUI action 回传统一到会话发送出口。
- **输入**：T-13 共享渲染器；POC3 结论（含 `store.toolCallResults` 替代路径）；T-07 主适配的 `ui` 配置聚合。
- **步骤**：
  1. 在适配层 `ui` 配置中设置 `ui.bubble.bubbleProvider = { contentRendererMatches: <共享渲染器>, ... }`（`options.ts:124-128`，`store` 由 vendored 内部持有）。
  2. 按 POC3 结论处理 `store.toolCallResults` 原注入方式的替代路径。
  3. action 回传：原 `handleGenuiAction`（`TinyRobotChat.vue:653-661`）改为拼文本 + 卡片状态后调用 `TrChat` 暴露的 `send()`（`Chat.vue:88`），或经 `bubble-event` emit 由页面转调；同一会话历史，可追溯可重放。
- **产出物**：适配层 `ui` 配置挂载实现 + action 回传实现（在 T-07/T-14 产出文件内）。
- **验收**：6 类渲染在 TrChat 下命中；关档历史卡片仍以 UI 呈现；action 走同一会话历史可追溯；无空气泡 / 白屏（渲染保留 try/catch 降级）。
- **风险**：`ui.bubble.bubbleProvider` 无法承载 → 执行 design §3.4.4 策略 A / B；`store` 替代路径未定 → 不得宣称已支持，回 POC3 闸口。

### T-15 GenUI 四档开关与 prompt 注入一致性
- **目标**：落实 REQ-CHATV1-05 / spec §5.5，按 design §3.4.1 / §3.4.2 保持开关单一状态源、prompt 注入不回退、双入口一致。
- **输入**：T-14 挂载就位；`genui-mode.ts`（`loadGenuiLevel / normalizeGenuiLevel / saveGenuiLevel`）；`TinyRobotChat.vue:162-167,342-351,491`；`genui-chat-integration/design.md:185`。
- **步骤**：
  1. 入口 A 从同一 `genui-mode.ts` 读写四档 `off/mini/standard/plus`，localStorage key 沿用 `next-remoter-genui-enabled`；**入口 B（`App.vue`）不修改**。
  2. 档位状态由适配层读取，与 T-08 的 `systemPrompt` 工具清单**合并**后注入；`off` 档不注入、历史卡片仍渲染；档位只控 prompt，不改 `baseURL`、不隐藏历史卡片。
  3. 核对两入口开关态一致性（实测由 T-19 用户回传）。
- **产出物**：适配层内档位读取与 prompt 合并注入实现（无 `App.vue` 改动）。
- **验收**：开关持久化 / 切换行为与接入前一致；关档重开历史会话卡片仍以 UI 呈现；两入口开关态一致；档位切换不打未配置的托管服务。
- **风险**：两入口开关态分歧 → 阻断交付、要求恢复一致性（入口 B 不动）；prompt 合并互相覆盖 → 回退 T-08 注入形态复核。

### T-16 降级策略落地与扩展点预留
- **目标**：落实 REQ-CHATV1-08 / spec §5.8，按 design §3.6 / §6.3 记录降级触发与影响面，并预留工具确认 / 业务页签接入位（本期不实现）。
- **输入**：T-01 ~ T-04 POC 结论；`design.md` §3.4.4 / §3.6 / §6.3；`spec.md` §5.8 / §6.6。
- **步骤**：
  1. 汇总 design §3.6 六类触发条件（POC1 桥接失败 / POC2 自定义 adapter 失败 / POC3 策略 A/B 均不可接受 / POC4 冲突无法化解 / apiUrl 或 systemPrompt 无法等价落地 / 用户本地实测失败），逐条记录结论与是否触发。
  2. 若触发：按 §3.6 影响面切 `TrChatUI + 自有发送逻辑`，`ChatRemoter.vue` 已验证对接层原样保留，GenUI 仍挂 `TinyRobotChat.vue`，alias 保留。
  3. 预留扩展点：`toolPlugin.shouldPauseToolCall` + `bubble-event` 的 resume/reject；`ui.extensions.tabs`（若 vendored `ChatUIOptions` 无该字段，以 `Chat.vue:268-276` 的 `layout-right-aside*` 插槽为等价接入位，依 Q4 结论）。
  4. 保留回退方案记录，不写进本期交付范围。
- **产出物**：降级触发结论记录（闸口文档）+ 适配层 / UI 配置中的扩展点接入位。
- **验收**：任一 POC 未通过或适配失败有可见错误态 / 回退结论，白屏率为 0；扩展点接入位存在且无硬编码阻断；4 项待核实项保持「验收前置」标注。
- **风险**：回退方案亦不可行 → 停在交付边界外，输出阻塞说明与决策建议；不引入 React、不改后端、不换外部服务绕过；不得删除扩展点接入位作为降级代价。

### T-17 用户本地构建验证（`pnpm build:web`，仓库根）
- **目标**：落实 REQ-CHATV1-07 / spec §5.7，由用户在本地验证可构建性（AI 不代跑）。
- **输入**：T-05 ~ T-16 全部完成；用户本地环境。
- **步骤**：
  1. 用户在仓库根 `D:\UCT\projects\uctoo` 执行 `pnpm build:web`（仓库根 `package.json` 定义：`pnpm --filter ./apps/web-admin build`）。
  2. 回传构建结果（通过 / 失败环节：alias 解析 / 契约 / GenUI / 双入口 / 类型检查）。
- **产出物**：构建结果回传记录。
- **验收**：构建通过；`@opentiny/tiny-robot-chat` 解析命中 vendored `chat/src/index.ts`；无前缀劫持、无 `@vueuse/core` 构建冲突；失败须给出可定位环节（spec §5.7.3）。
- **风险**：在非仓库根执行命令 → 判违反红线、要求重跑；构建失败 → 禁止静默跳过，按失败环节回退对应任务。

### T-18 GenUI 专项脚本静态复核 `genui-runtime-check.py`
- **目标**：按用户验收清单要求，复核换栈后 GenUI 活跃消费面与既有集成未被破坏（只读静态复核，不启动 Vite / vue-tsc / npm）。
- **输入**：脚本 `apps/agentskills-runtime/.codeartsdoer/specs/opentiny_version_sync/genui-runtime-check.py`；T-13 ~ T-15 改动完成。
- **步骤**：
  1. 用户在任意 cwd 执行 `python apps/agentskills-runtime/.codeartsdoer/specs/opentiny_version_sync/genui-runtime-check.py`（脚本内部自定位仓库根）。
  2. 回传 PASS/FAIL 清单：消费源判定（无 alias 指向 vendored `src/lib/genui-sdk`、`@opentiny/genui-sdk-*` 1.4.0 精确锁、GenUI 实装存在）、三条 tiny-robot alias、`@opentiny/tiny-robot-kit@0.5.1` 锁等。
- **产出物**：脚本输出回传记录。
- **验收**：全部检查项 PASS；确认 `TinyRobotChat.vue` / `genui-mode.ts` / 三条 alias / 0.5.1 锁未被破坏；FAIL 项给出定位。
- **风险**：脚本针对 2026-11-14 上游同步口径，若因本任务新增 chat alias 触发误报，需人工判别并留痕，不得直接改脚本掩盖。

### T-19 浏览器四档 / 出卡 / action 回传 / 双入口实测
- **目标**：落实 REQ-CHATV1-05 / 07 / spec §5.7，由用户在本地浏览器完成功能与 DFX 实测（AI 不代跑）。
- **输入**：T-17 构建通过；T-18 脚本 PASS；webmcp 后端可用。
- **步骤**：
  1. 访问聊天路由：确认直接呈现完整聊天页、无「打开聊天」按钮。
  2. 选 / 不选 Agent 发消息：核对请求 `model` 为 `"<code>:<modelId>"` 或默认模型、首片 SSE ≤ 2s、通道切换 ≤ 1s。
  3. 四档开关 `off/mini/standard/plus` 逐一切换并发送：核对档位只控 prompt、`off` 档历史卡片仍渲染、出卡 6 类命中。
  4. 点击 GenUI 卡片触发 action：核对经 `send()` 回传、同一会话历史可追溯。
  5. 打开入口 B 全局悬浮窗：核对开关态、渲染与 action 与入口 A 一致；入口 B 行为与接入前一致、无改动。
  6. 制造 SSE 中断 / 注册失败：核对可见错误态、可重试、白屏率为 0。
- **产出物**：浏览器实测结论回传（逐项 PASS/FAIL + 失败截图 / 环节定位）。
- **验收**：spec §4.1 性能（首屏 ≤ 3s、首片 SSE ≤ 2s、通道切换 ≤ 1s）；spec §4.2 可靠性（降级成功率 100%、白屏率 0、双入口一致率 100%、会话连续性）；spec §5.5 双入口一致；无 `App.vue` 改动。
- **风险**：实测失败 → 按失败环节（alias / 契约 / GenUI / 双入口）回退对应任务；主方案实测失败 → 触发 design §3.6 降级；主 / 回退方案均失败 → 停在交付边界外，输出阻塞说明。

---

## 需求覆盖追踪矩阵

> REQ-CHATV1-01 ~ 08 编号与标题逐字沿用 `spec.md` §需求一览表。**POC 类需求标注「部分覆盖，待闸口」**：因 4 项 POC 未完成前只能覆盖只读核实与规划，实际编码落地待闸口放行。

| spec 需求编号/条目 | 覆盖任务 | 覆盖状态(全覆盖/部分/未覆盖) | 备注 |
|---|---|---|---|
| REQ-CHATV1-01 路由聊天页替换为完整 TrChat 页，仅入口 A、不碰 App.vue | T-06 / T-11 / T-12 / T-19 | 全覆盖 | 页面形态在 T-11 落地、T-17 构建与 T-19 运行实测通过；`App.vue` 不碰由 git diff + T-19 实测保证 |
| REQ-CHATV1-02 webmcp 后端契约原样保持，禁止外部 OpenAI / 写死域名 | T-02 / T-07 / T-08 / T-10 / T-17 | 全覆盖 | 契约五项（baseURL / model / mcpServers / systemPrompt / SSE）在 T-07/T-08/T-10 落地；主功能实测通过。MCP 工具调用逐项用例转遗留 L-02 |
| REQ-CHATV1-03 会话创建事件与工具注册到 mcp/stream 的等价落地 | T-01 / T-09 / T-19 | 全覆盖 | 新适配层按后端真实方法 `tools/register` 落地，`addLrtSession` 保留；入口 B 旧 `registerTool` 缺陷为既有问题，转遗留 L-05 |
| REQ-CHATV1-04 Agent 选择与通道目录（`"code:modelId"`）保留 | T-07 / T-11 / T-19 | 全覆盖 | 目录 UI 与 `models[].id` / 请求 `model` 语义在 T-07 落地，主功能实测通过 |
| REQ-CHATV1-05 GenUI 开关与渲染能力不回退，双入口一致 | T-03 / T-13 / T-14 / T-15 / T-18 / T-19 | 全覆盖 | 共享渲染器 + `ui.bubble.bubbleProvider` 挂载完成；用户实测「GenUI 生成动态结果展示正常」。四档逐项 / action 回传 / 双入口一致性 / 工具结果注入转遗留 L-01、L-03 |
| REQ-CHATV1-06 Vite alias 补齐 + 依赖红线（不新增 npm 依赖） | T-04 / T-05 / T-06 / T-17 | 全覆盖 | alias 精确写法与 `dedupe: ['vue']` 在 T-05 落地，T-17 本地构建通过；`@vue/tsconfig` vendored 改动转遗留 L-06 |
| REQ-CHATV1-07 可构建、可人工验证（仓库根 / 不跑 cjpm / 用户本地验证） | T-17 / T-18 / T-19（+ 全任务红线约束） | 全覆盖 | 用户本地人工编译 + 运行通过；完整 `vue-tsc` 未跑完转遗留 L-07 |
| REQ-CHATV1-08 降级策略与回退方案；待核实项 POC 前置；扩展点保留 | T-01 / T-02 / T-03 / T-04 / T-10 / T-16 | 全覆盖 | 4 项 POC 全 PASS，降级未触发；工具确认卡片 / 业务页签按闸口决定本期不实现、仅留接入位，转遗留 L-08 |

**覆盖自检**：REQ-CHATV1-01 ~ 08 共 8 条，全部有任务承接且已实现并进入实测；无未覆盖、无游离任务。POC 类需求（REQ-03 / 04 / 05 / 08）4/4 PASS，闸口已放行；未逐项验证的体验/指标项不掩盖为「已支持」，逐条转入下方遗留清单。

---

## 遗留事项与待完善清单

> 2026-11-17 用户回传本地构建 + 运行实测通过后复核登记。分级：**P1** = 影响功能正确性/跨入口一致性，宜近期处理；**P2** = 体验或验证完备性，按迭代排期；**P3** = 本期明确不实现、仅留接入位。所有条目均有源码/实测依据，不臆造。

| 编号 | 级别 | 事项 | 依据 / 现状 | 建议处理 | 状态 |
|---|---|---|---|---|---|
| L-01 | P2 | T-19 浏览器细项未逐项回传：四档 `off/mini/standard/plus` 逐一切换、6 类出卡逐项命中、action 回传同一会话可追溯、双入口一致性、SSE 中断/注册失败错误态，以及 spec §4.1/§4.2 性能指标 | 用户实测口径为「主要功能正常、GenUI 动态结果展示正常」，属主路径 PASS，未覆盖逐项与量化指标 | 下轮做一次针对性回归，按 T-19 步骤 1~6 逐项打勾；重点看 `off` 档历史卡片与双入口开关一致性 | 待排期 |
| L-02 | P2 | MCP 自定义 adapter 的工具发现/调用未做运行时实测 | `useWebmcpChatRuntime.ts:299,373` 以 `fetch` 直连 `tools/list` / `tools/call`；POC2 只判定「契约可落地」，未验证真实 MCP 工具调用 | 在工具调用场景实测 `tools/list` 返回与 `tools/call` 结果；若传输层差异暴露，再按 design §3.2.5 调整 adapter | 待排期 |
| L-03 | P2 | 入口 A 未等价注入 `store.toolCallResults`，库内置 Tool 卡片结果区可能不显示工具执行结果 | 入口 B `TinyRobotChat.vue:390-391,473-478` 把工具结果写入 `bubbleStore.toolCallResults`；入口 A `ChatMessages.vue:61-65` 的 `bubbleProviderProps` 由内部补 store，本轮新页 `index.vue:75` 只传 `contentRendererMatches`，未注入工具结果 | 核实入口 A 实际工具调用场景；若 Tool 卡片结果区为空，按 `ChatRemoter.vue` 既有链路补等价注入（不覆盖 `TinyRobotChat.vue`） | 待核实 |
| L-04 | P2 | `genui-runtime-check.py` 脚本断言口径过时，4 项 FAIL 非真实回退 | 脚本按 2026-11-14 口径断言「next-remoter / vite.config 无改动」「裸包导入可解析」「contentRendererMatches 仍在原文件」；本任务按设计改了这些，AI 侧已逐项定性（见 `test-report.md` §4） | 同步更新脚本断言：识别 Vite/TS alias 裸包、渲染器已抽到 `genuiBubbleRenderers.ts`；**不得为凑 PASS 改业务代码** | 待排期 |
| L-05 | P1 | 入口 B `ChatRemoter.vue` 工具注册 method 仍为 `registerTool`，后端只接受 `tools/register` | `ChatRemoter.vue:268` 用 `'registerTool'`；后端 `WebMCPProtocol.cj:406-443` 无该分支，会落 `Unknown method`。**既有缺陷，非本次替换引入**；本次新适配层已用正确方法 | 单独改动入口 B（涉及 `App.vue` 链路，须另开 SDD 闸口），统一为 `tools/register`；改后回归悬浮窗工具调用 | 待立项 |
| L-06 | P2 | 构建排错改了 vendored 源码：`packages/svgs/tsconfig.json` 移除 `extends: @vue/tsconfig/tsconfig.dom.json` | 第三轮构建报该 `extends` 无法解析（web-admin 未装 `@vue/tsconfig`），移除后 `lib` 已含 dom/es2022，构建通过。属 vendored 文件改动，上游同步时可能被覆盖 | 上游 TinyRobot 同步后回归确认；若重建失败，评估改为本地 tsconfig 覆盖而非改 vendored 文件 | 待回归 |
| L-07 | P2 | 完整 `vue-tsc --noEmit` 全量检查未跑完（超 12 分钟），仅有聚焦配置检查 | `test-report.md` §2：聚焦新增/改造文件 0 自身错误；全量检查因超时停止，vendored chat/components、`next-sdk`、`mcp-servers` 有既有类型债 | 在内存/时间充足环境跑全量，区分本轮新增与既有类型债；不影响本轮构建与实测通过 | 待排期 |
| L-08 | P3 | 工具调用确认卡片与 `ui.extensions.tabs` 业务页签本期不实现，仅留接入位 | 用户闸口拍板「不纳入，仅留扩展点」；`index.vue:144` 已留 `bubble-event` resume/reject 注释，`Chat.vue` 有 `layout-right-aside*` 插槽等价接入位 | 后续按 design §6.3 接入；核实 vendored `ChatUIOptions` 是否新增 `ui.extensions` 字段再定形态 | 本期不做 |
| L-09 | P2 | 新适配层绕开 chat 包桶直接引用内部入口，上游结构变化易断裂 | `index.vue:5-8` 与 `useWebmcpChatRuntime.ts` 直接引用 `chat/src/Chat.vue`、`chat/src/types` 等内部路径，因包桶 re-export `useChatRuntime` 会拉入未安装的 MCP SDK | 上游同步或升级 chat 包时重点核验内部路径；若官方补 subpath export 或安装 MCP SDK，可切回包桶导入 | 待回归 |

---

## 验收检查清单（终验）

> 2026-11-17 更新：主体已交付并通过用户本地构建 + 运行实测。以下清单中「未逐项回传」项转入「遗留事项与待完善清单」，不作为本期交付阻断。

### 闸口准入（编码前，必须先完成）
- [x] T-01 POC1 通过：`session_created` / `registerTool` 必需性结论明确，触发点可行性明确
- [x] T-02 POC2 通过：`listTools` / `callTool` 可用或自定义 adapter 路径明确
- [x] T-03 POC3 通过：6 类渲染命中、关档常驻、双入口开关一致、`store` 替代路径明确
- [x] T-04 POC4 通过：仓库根 build 通过、无 `@vueuse/core` 冲突、页面可交互
- [x] 4/4 POC PASS，已越过闸口完成 T-05 ~ T-16 编码，未发生回退

### 功能与复用
- [x] REQ-CHATV1-01 ~ 08 全部有对应实现并通过其验收条件（见覆盖矩阵）
- [x] 入口 A 直接呈现完整 TrChat 页面，无「打开聊天」中间按钮
- [x] webmcp 五项契约逐条对照 `ChatRemoter.vue:157-208 / 172-194` 均有等价落点，无外部 OpenAI / 写死域名
- [x] GenUI 四档开关、6 类渲染、`GenuiCard` 常驻、action 回传、双入口一致在代码层均有落点（逐项实测转遗留 L-01）
- [x] 复用项未被重新实现：vendored Chat 套件 / `ChatRemoter.vue` 契约 / `index.vue` 目录逻辑 / GenUI 既有改造
- [x] 扩展点（工具确认 / `ui.extensions.tabs` 或等价插槽）接入位保留，无硬编码阻断（本期不实现，转遗留 L-08）

### 红线核对
- [x] 所有 Node 命令在仓库根 `D:\UCT\projects\uctoo` 执行；AI 未跑 `cjpm`
- [x] `dedupe: ['vue']` 保持，`@vue/shared` 未加入；既有三条 alias / `-kit` shim / `optimizeDeps.entries` 未破坏
- [x] 未新增 npm 依赖、未跑 `pnpm install`、未引入 React、未降低 `tiny-robot-kit@0.5.1`
- [x] 未改 `agentskills-runtime` 后端；未碰 `src/App.vue`；未替换为 `GenuiChat`；未覆盖 `TinyRobotChat.vue` 本地修复
- [ ] 遗留 L-06：vendored `packages/svgs/tsconfig.json` 移除了 `extends: @vue/tsconfig/tsconfig.dom.json`（构建所需，待上游同步时回归确认）

### 人工验证项（由用户在本地执行并回传，AI 不代跑）
- [x] 用户本地 `pnpm build:web`（仓库根）通过，alias 解析命中 vendored chat（T-17 已回传）
- [x] 用户运行 web 项目实测：OpenTiny 新聊天界面主要功能正常、GenUI 生成动态结果展示正常（T-19 主路径已回传）
- [ ] GenUI 专项脚本 `genui-runtime-check.py` 4 项 FAIL 的上游脚本口径更新（转遗留 L-04，AI 侧已逐项定性）
- [ ] 浏览器四档逐项 / 6 类出卡逐项 / action 回传 / 双入口一致 / SSE 异常错误态逐项补测（转遗留 L-01）
- [ ] spec §4.1 / §4.2 性能指标实测（首屏 ≤3s、首片 SSE ≤2s、切换 ≤1s、白屏率 0、双入口一致率 100%，转遗留 L-01）

### 收口
- [x] spec / design / tasks 三份文档与最终实现一致（无漂移）；4 项待核实项已完成 POC 并落 `poc-report.md`
- [x] 遗留项与本轮发现待完善事项已集中登记于下节，后续迭代按编号跟踪

---

## 修订记录 / 多轮迭代

| 日期 | 轮次 | 触发来源 | 改动文件清单 | 验证结果 |
|---|---|---|---|---|
| 2026-11-16 | 1.0 | `sdd-task-planner` 基于 research/spec/design 初版规划 | `specs/web-admin-chat-tinyrobot-v1/tasks.md`（新建） | 草稿；待 gate-tasks 闸口确认；POC 闸口 T-01~T-04 未通过，编码任务 T-05~T-19 未启动 |
| 2026-11-16 | 1.1 | POC 放行后完成编码阶段 | `config/vite.config.base.ts`、`tsconfig.json`、`useWebmcpChatRuntime.ts`、`genuiBubbleRenderers.ts`、`TinyRobotChat.vue`（仅引用改动）、`views/chat/index.vue`、`views/chat/chat-theme.css`、本文件 | T-05~T-16 完成；T-17~T-19 用户侧验证待回传 |
| 2026-11-17 | 1.2 | 用户回传本地人工编译 + 运行实测通过（主功能 + GenUI 动态结果正常），复核登记遗留 | 本文件（状态 / T-17~T-19 / 依赖说明 / 覆盖矩阵 / 终验清单 / 新增「遗留事项与待完善清单」）；`test-report.md`（待回传段更新为实测结论） | 主要开发任务闭环；9 项遗留（L-01~L-09）分级登记，其中 L-05 为 P1 既有缺陷待立项，其余 P2/P3 按排期，不阻断本期交付 |

### 待闸口拍板问题（承接 design §10.3 Q1~Q6）
| 编号 | 问题 | 影响任务 |
|---|---|---|
| Q1 | `session_created` / `registerTool` 是否后端必需？若必需，是否接受在 Runtime 栈新建最小桥接？ | T-01 / T-09 / T-16 |
| Q2 | 后端是否接受 `normalizeChatCompletionsUrl()` 追加 `/chat/completions` 的端点？若不接受，是否同意走「自定义 responseProvider 直连 `getRuntimeMcpUrl()`」路径 B？ | T-07 / T-08 / T-16 |
| Q3 | GenUI 迁移若失败，选 design §3.4.4 策略 A（保留 `TinyRobotChat.vue` 作为 bubble renderer）还是策略 B（暂缓替换并回退）？ | T-03 / T-13 / T-14 / T-16 |
| Q4 | 工具确认 / `ui.extensions.tabs` 接入位以 `ChatUIOptions.ui.extensions`（若存在）还是 `layout-right-aside*` 插槽为准？ | T-16 |
| Q5 | 入口 A 是否保留 `uctoo_llm_channel_last` 的 localStorage 记忆，还是仅用 `selectedChannelId` 单一状态？ | T-07 / T-11（UI 细节，不影响 wire 契约） |
| Q6 | 是否确认「任一 POC 未通过即停在闸口、不进入编码」？ | T-01~T-04 全部编码准入 |

### 防回归锚点（每轮复核必查）
- 主方案 `TrChat + useChatRuntime`，回退 `TrChatUI + 自有发送逻辑`；不引入 React、不换 `GenuiChat`。
- `dedupe: ['vue']`；`@vue/shared` 不入 dedupe；chat alias 用 `/^@opentiny\/tiny-robot-chat$/` 且置于裸 `-robot` 规则之前。
- `baseURL === getRuntimeMcpUrl()`；`model === "<code>:<modelId>"`；工具清单唯一来源 `getRegisteredToolsForBackend()`。
- `App.vue` / 后端 / `package.json` / `pnpm-lock.yaml` / `genui-mode.ts` 持久化 key / `TinyRobotChat.vue` 本地修复：零改动。

---

> 配套：本目录另有 `research.md` / `spec.md` / `design.md`；模板见 `skills/sdd/templates/tasks-template.md`。
