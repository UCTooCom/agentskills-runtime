# webmcp-agent-web-operation 复核记录

> 复核时间：2026-11-23
> 复核依据：
> - 最新运行日志：[agentskills-runtime-20261123-214125.log](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log)
> - 失败截图：[webmcp_operation_fail4.png](file:///D:/UCT/projects/uctoo/apps/web-admin/src/views/website/assets/img/misc/webmcp_operation_fail4.png)
> - 工程文档：`problem-analysis.md`、`research.md`、`spec.md`、`design.md`、`tasks.md`、`review-vs-opentiny-official.md`
> - 相关源码：
>   - [WebMCPToolHelper.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/WebMCPToolHelper.cj)
>   - [PendingToolCallManager.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/PendingToolCallManager.cj)
>   - [WebMCPProtocol.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj)
>   - [tool-call-bridge.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/webmcp/tool-call-bridge.ts)
>   - [tool-executor.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/webmcp/tool-executor.ts)
>   - [useLrtEvent.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/composables/useLrtEvent.ts)
>   - [eventStream.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts)
>   - [App.vue](file:///D:/UCT/projects/uctoo/apps/web-admin/src/App.vue)

## 1. 本轮复核范围

本轮只复核 **Agent 通过 WebMCP 协议操作当前 Web 页面** 这条链路，不重复覆盖普通聊天串号验收。用户提供的实测矩阵为：

| 浏览器 | 账号 | 会话目标 | 现象 | 结论 |
|---|---|---|---|---|
| Chrome | demo 管理员 | 第 1 轮：查询南京到深圳火车票 | 成功 | 普通聊天 + 非页面工具链路可用 |
| Chrome | demo 管理员 | 第 2 轮：通过 WebMCP 查询 entity 表中 link 列含 uctoo 的数据 | 失败 | 页面工具执行链路未闭环 |
| Edge | test1 用户 | 查询深圳天气 | 成功 | 多用户普通聊天隔离正常 |

因此本轮要回答的问题不是“聊天是否串号”，而是：**前端工具已经能被 runtime 发现后，为什么 agent 调用页面工具时仍没有真正执行并回传结果。**

## 2. 当前进度判断

结合最新日志与工程文档，当前链路状态如下：

| 链路阶段 | 状态 | 证据/说明 |
|---|---|---|
| ① 前端注册业务/页面工具 | 通过 | 日志显示两次 `tools/register`，各成功注册 23 个工具 |
| ② 工具上报到 runtime 并合并进 agent 工具集 | 通过 | 日志显示 `tools/list returning 97 tools`，其中包含 `query-entity-list`、`page-agent-tool`、`navigate_url` 等 |
| ③ agent 决策调用前端工具 | 通过 | agent 不再新开 9222 独立浏览器，而是直接调用 `page-agent-tool` / `query-entity-list` |
| ④ runtime 将 `tool_call` 推给前端 | 部分通过 | 日志有 `tool_call pushed`，说明 runtime 侧 push 返回 true；但前端未消费执行 |
| ⑤ 前端执行 `document.modelContext.executeTool` | 失败 | 最新日志对应运行中无执行证据，也无 `/tool-result` |
| ⑥ 前端回传结果，runtime 唤醒等待协程 | 失败 | 全日志无 `WebMCP tool-result request received` |
| ⑦ agent 基于页面结果作答 | 失败 | 四次调用均等到 120 秒超时后给失败说明 |

结论：**T-016（前端工具注册/上报/发现）已实测通过，T-017（`tool_call` 下行消费与执行回传）是当前唯一阻塞端到端打通的 P0 断点。**

## 3. 最新日志证据链

### 3.1 工具注册与发现已打通

- 第一次注册：21:54:26 起，收到 `tools/register`，批量注册 23 个工具，见日志 [L2024-L2051](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L2024-L2051)。
- 第二次注册：21:54:35 起，再次收到 23 个工具注册，见日志 [L2258-L2285](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L2258-L2285)。
- agent 工具发现：21:55:34，`tools/list returning 97 tools`，见日志 [L2833](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L2833)。

这与历史问题“前端工具根本没有上报到 backend”已经不同。当前不是发现不到工具，而是发现后执行不回来。

### 3.2 多用户普通聊天仍然正常

- demo 会话请求：sessionId `8330055a-a6f2-40c8-892d-90fef2c92a1f`，当前用户为 demo，见日志 [L3415-L3417](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L3415-L3417)。
- test1 会话请求：sessionId `f19a0477-bd3d-4b6c-b19a-9982403c9111`，当前用户为 test1，见日志 [L3528-L3530](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L3528-L3530)。

普通聊天成功不构成 WebMCP 页面操作成功的证明，但能排除本轮失败由会话隔离或基础聊天通道问题导致。

### 3.3 失败点：`tool_call` 已推送，但前端未回传结果

22:30:34 起，demo 当前 `/events` 连接在线：

- `/events` 请求进入并指定 session `8330055a-...`，见日志 [L6601-L6607](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L6601-L6607)。
- 会话 hijack 成功，见日志 [L6679](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L6679)。
- 历史 checkpoint 按当前会话过滤并加载 59 条历史消息，见日志 [L6714-L6715](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L6714-L6715)。

随后 agent 连续调用前端工具，但均无结果回传：

1. 22:30:41 调用 `page-agent-tool`（`browserState`），见日志 [L6742-L6744](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L6742-L6744)；22:32:41 超时，见日志 [L6869](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L6869)。
2. 22:32:41 调用 `page-agent-tool`（`searchTree`），见日志 [L6885-L6887](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L6885-L6887)；22:34:41 超时，见日志 [L7020](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L7020)。
3. 22:34:41 调用 `query-entity-list`（filter 中 link 包含 `uctoo`），见日志 [L7037-L7039](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L7037-L7039)；22:36:41 超时，见日志 [L7173](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L7173)。
4. 22:36:41 再次调用 `page-agent-tool`，见日志 [L7229-L7231](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L7229-L7231)；22:38:41 超时，见日志 [L7357](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L7357)。
5. agent 最终向用户返回“前端通道四次超时，未收到前端响应”的失败结论，见日志 [L7364](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261123-214125.log#L7364)。

补充量化证据：

- 最新日志中 `tool_call timed out` 共出现 7 次：其中 3 次来自更早的 `get_connection_status` 探测，4 次来自本轮 entity 查询的真实前端工具调用。
- 最新日志中 `WebMCP tool-result request received` 与 `Tool result handled` 命中数均为 **0**。

也就是说：**runtime 侧确实生成了 callId 并阻塞等待，前端侧没有把执行结果 POST 回来。**

## 4. 根因判断

### 4.1 直接根因：`tool_call` 帧到达 `/events` 后没有执行器消费

[problem-analysis.md §9](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/.codeartsdoer/specs/webmcp-agent-web-operation/problem-analysis.md#L326-L354) 已将本轮现象归纳为：

> 上报链与工具发现已通，断在 `tool_call` 下行消费。

这个判断与最新日志完全一致：

1. runtime 的 [WebMCPToolHelper.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/WebMCPToolHelper.cj) 通过 `SSEConnectionManager.pushMessage(sessionId, "tool_call", ...)` 下发调用，日志中的 `tool_call pushed` 证明 push 没有失败。
2. 当前在线的是 `/events` 通道，不是历史上的 `/sse` 专用通道。
3. 在失败发生时，前端两条 `/events` 消费链路都只处理 `lrt_event`：
   - [useLrtEvent.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/composables/useLrtEvent.ts)
   - [eventStream.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts)
4. 因为没有把 `tool_call` 事件转发给通用执行器，`document.modelContext.executeTool` 没有被调用，`/tool-result` 自然不会发生。

所以失败不在 runtime 推送段，也不在 agent 决策段，而在 **前端 `/events` 的 `tool_call` 帧未接入执行器**。

### 4.2 为什么“已经重新编译 web”仍不能证明 T-017 已生效

工程文档中的 [tasks.md T-017](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/.codeartsdoer/specs/webmcp-agent-web-operation/tasks.md#L850-L879) 已经提出新增 [tool-call-bridge.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/webmcp/tool-call-bridge.ts) 与 [tool-executor.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/webmcp/tool-executor.ts)，把 `/events` 中的 `tool_call` 统一转发给 `next-sdk:tool-call` 并调用 `document.modelContext.executeTool`。

但本轮复核发现一个关键时间顺序：

- 最新失败日志中的真实工具调用发生在 **22:30:41 ～ 22:38:41**；
- T-017 相关源码文件的最后修改时间为：
  - `tool-call-bridge.ts`：2026-11-23 22:59:39
  - `tool-executor.ts`：2026-11-23 23:00:05
  - `useLrtEvent.ts`：2026-11-23 23:00:19
  - `eventStream.ts`：2026-11-23 23:00:34
  - `App.vue`：2026-11-23 23:03:48

因此，**用户这次提供的失败日志对应的运行态，不包含磁盘上最新的 T-017 修复代码。** 该日志能证明“T-017 修复前的失败根因”，但不能证明“T-017 已构建并运行成功/失败”。

这一点必须明确，否则容易误判为“T-017 已经上线但无效”。当前更准确的表述是：

> 最新日志证明 T-017 的问题定位是对的；T-017 源码已落盘，但尚未被最新失败运行包含，也尚未形成新的端到端通过证据。

## 5. 已开发部分复核

### 5.1 runtime 侧

已实现且与最新日志一致的部分：

| 组件 | 结论 |
|---|---|
| `WebMCPProtocol.handleToolsRegister` | 前端工具注册能进入 runtime 并写入注册表 |
| `FrontendToolRegistry` / `getTools()` | 前端工具被合并进 agent 工具发现集合 |
| `WebMCPToolHelper.executeToolCall` | 能生成 callId、push `tool_call`、注册 pending 调用并阻塞等待 |
| `PendingToolCallManager` | 能按 120 秒超时唤醒并返回失败 |
| `/tool-result` 控制器 | 端点存在，但本轮日志没有收到任何回传，因此未形成正向验证 |

runtime 侧当前不是主断点。除非 T-017 重新构建后前端已有 `/tool-result` 请求而 runtime 仍不能唤醒，否则不优先改 runtime。

### 5.2 前端侧

当前磁盘上已有 T-017 设计中的关键文件：

| 文件 | 预期职责 | 本轮状态 |
|---|---|---|
| [tool-call-bridge.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/webmcp/tool-call-bridge.ts) | 接收后端 `tool_call`，按 callId 去重，派发 `next-sdk:tool-call` | 源码已落盘，但未包含在失败运行中 |
| [tool-executor.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/webmcp/tool-executor.ts) | 监听 `next-sdk:tool-call`，调用 `document.modelContext.executeTool` 并 POST `/tool-result` | 源码已落盘，但未包含在失败运行中 |
| [useLrtEvent.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/composables/useLrtEvent.ts) | EventSource 消费 `/events`，应接入 bridge | 源码已接入 bridge，但未包含在失败运行中 |
| [eventStream.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts) | fetch 流消费 `/events`，应接入 bridge | 源码已接入 bridge，但未包含在失败运行中 |
| [App.vue](file:///D:/UCT/projects/uctoo/apps/web-admin/src/App.vue) | 启动 tool executor、注册 session、处理 tool response | 源码已改动，但未包含在失败运行中 |

因此前端当前不是“没有修复”，而是“修复尚未进入可验证运行态”。

## 6. 下一轮验收与排查矩阵

下一轮必须先完成一次 **包含 T-017 的 web 重新构建/热更新**，再让用户复现同一 entity 查询场景。验收不能只看最终答案，必须同时采集 runtime 日志和浏览器 Console 日志。

### 6.1 通过标准（最小集）

必须同时满足：

1. runtime 日志仍出现 `tools/register` 与 `tools/list returning ...`，且包含 `query-entity-list` / `page-agent-tool`。
2. runtime 日志出现 `tool_call pushed`，且后续 **不再出现** 该 callId 的 `tool_call timed out`。
3. runtime 日志出现 `WebMCP tool-result request received` 与 `Tool result handled`，callId 与推送一致。
4. 浏览器 Console 出现 bridge / executor 关键日志，例如：
   - `[tool-call-bridge] dispatch backend tool_call`
   - `[tool-executor] start`
   - `[tool-executor] execute ...`
   - `[tool-executor] result ...`
5. 浏览器 Network 中出现对 `/api/v1/uctoo/webmcp/tool-result` 的 POST 请求，状态 200。
6. agent 最终回答基于页面工具结果，而不是“前端通道超时”。

### 6.2 若仍失败，按以下分支定位

| 现象 | 最可能断点 | 下一步 |
|---|---|---|
| Console 无任何 `[tool-call-bridge]` | T-017 未进运行包，或 `/events` 消费者未启动 | 先确认 web 构建是否包含最新源码；检查 `App.vue` 是否调用 bridge 初始化、`addLrtSession(loginSessionId)` 是否执行 |
| 有 bridge 日志，但无 `[tool-executor] execute` | executor 未启动或 `next-sdk:tool-call` 未被监听 | 检查 `App.vue` 是否在挂载后调用 `startToolExecutor()`，以及是否有更早异常中断初始化 |
| 有 `execute`，但报 descriptor missing | 当前页面 `modelContext` 未注册目标工具 | 对 `query-entity-list` 先停留在 entity 页面再发起；对 `page-agent-tool` 检查 app 级 page tool 初始化 |
| 有执行结果，但无 `/tool-result` 请求 | executor 回传失败或地址/鉴权不对 | 检查 `AGENT_URL`、Cookie/鉴权、Network 错误 |
| 有 `/tool-result`，但 runtime 仍超时 | runtime pending 唤醒键不匹配 | 检查 callId、sessionId、route 透传是否一致，再进入 runtime 侧排查 |

## 7. 次生风险与边界问题

以下问题不是本轮 entity 操作失败的直接根因，但需要在后续验收中继续关注：

1. **工具注册表存在全局共享迹象**。日志中两个账号注册的工具最终都能进入全局工具列表；执行时 push 仍按当前 session 进行，因此本轮失败不是工具串号。但从权限与工具可见性角度，后续仍应验证 A 用户不会看到或调用 B 用户私有工具。该事项应并入 `agent-rbac-delegation-v1` 的工具项验收，而不是在本工程提前扩大范围。
2. **`/events` 双消费者去重必须实测**。T-017 同时接 `useLrtEvent` 与 `eventStream`，必须验证同一 callId 只执行一次、只回传一次，否则可能引入重复操作或重复结果。
3. **`get_connection_status` 超时是同根预警**。本轮日志中它比 entity 查询更早出现超时，说明只要 `tool_call` 没有消费器，所有前端工具类调用都会失败，不只是 entity。
4. **完整 accessToken 仍出现在日志中**。这是独立安全问题，不应混入 WebMCP 功能验收；建议在后续委托凭据/日志脱敏阶段统一处理。
5. **本轮不修改任何 `.cj`，不运行编译**。复核结论仅基于日志、截图、工程文档和当前磁盘源码静态检查。

## 8. 结论

本轮最新日志证明：

1. **前端工具注册与 runtime 发现已经打通**，历史上的“工具未上报/未发现”问题不再是当前阻塞点。
2. **当前失败的直接根因是 `tool_call` 下行帧没有被前端执行器消费**，导致 `document.modelContext.executeTool` 未执行、`/tool-result` 零回传，runtime 阻塞到 120 秒超时。
3. **T-017 修复已在磁盘源码中存在，但其文件修改时间晚于本次失败日志中的实际调用时间**，因此本次失败运行尚未验证 T-017 是否生效。
4. 当前最优先动作不是继续修改 runtime，而是：**使用包含 T-017 的最新 web 构建重新复现 entity 查询，同时采集 runtime 日志与浏览器 Console/Network 证据**，再按 §6 的分支矩阵判断是否还有第二层断点。

一句话总结：**上报链已通，发现链已通，决策链已通；当前卡在前端执行回传链。T-017 方向正确，但尚缺“包含 T-017 的新运行态”的端到端证据。**
