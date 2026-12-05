# web-admin 聊天页替换为 TinyRobot v1.0 — 测试报告

- 关联：`spec.md` / `design.md` / `tasks.md` / `poc-report.md`
- 日期：2026-11-16（初版）/ 2026-11-17（实测结论回填）
- 阶段：code 完成；用户本地构建 + 运行实测通过（主功能 + GenUI 动态结果展示正常）；未逐项验证项转 `tasks.md`「遗留事项与待完善清单」L-01~L-09

## 用户实测结论回填（2026-11-17）

> 用户原话口径：已人工编译 web 项目并运行，实测新版本替换为 OpenTiny 官方聊天界面**主要功能正常，GenUI 生成动态结果展示也正常**。

| 项 | 结论 | 说明 |
|---|---|---|
| 生产构建（T-17） | PASS | 用户本地人工编译通过，替代本沙箱受 `wmic.exe` 拦截无法给出的构建证据；Vite/TS alias 解析链路通过 |
| 运行 / 页面主路径（T-19） | PASS | 新聊天页可直接交互，OpenTiny 官方界面主要功能正常 |
| GenUI 动态结果（T-19） | PASS | 生成式 UI 动态结果正常呈现，未回退 |
| 四档逐项 / 6 类出卡逐项 / action 回传 / 双入口一致 / 性能指标 | 未逐项回传 | 主路径 PASS 不覆盖逐项与量化指标，转遗留 L-01 跟踪，不宣称「已全部验证」 |

## 1. 本轮已完成的静态核验

| 项 | 结论 | 依据 |
|---|---|---|
| Vite chat alias | PASS | `config/vite.config.base.ts` 使用 `/^@opentiny\/tiny-robot-chat$/`，位于字符串 `@opentiny/tiny-robot` 规则之前 |
| TypeScript 路径 | PASS | `apps/web-admin/tsconfig.json` 新增 `@opentiny/tiny-robot-chat` → `src/lib/tiny-robot/packages/chat/src/index.ts` |
| dedupe 红线 | PASS | 仍为 `dedupe: ['vue']`，未回退加入 `@vue/shared` |
| webmcp baseURL | PASS | 适配层唯一来源 `getRuntimeMcpUrl()`，未写死外部域名 |
| 模型语义 | PASS | `ChatModelOption.id` 与请求 `model` 均为 `<code>:<default_model>` |
| 工具注册 | PASS | 使用后端支持的 `tools/register`，不再是旧入口 B 的 `registerTool` |
| 工具清单 | PASS | 唯一来源 `getRegisteredToolsForBackend()`，注入 system prompt |
| 会话/LRT | PASS | 首轮 `beforeSend` 触发 `ensureSession()`，内部调用 `addLrtSession()` |
| 通道记忆 | PASS | 保留 `uctoo_llm_channel_last` localStorage key |
| GenUI prompt | PASS | 入口 A 复用 `genui-mode.ts` + `buildGenuiPrompt()`，`off` 档返回空片段，历史卡片仍由渲染器呈现 |
| GenUI 渲染 | PASS（静态） | 6 类 renderer 抽到 `genuiBubbleRenderers.ts`；入口 A 挂 `ui.bubble.bubbleProvider`，入口 B 仅改工厂引用 |
| 扩展点 | PASS（预留） | TrChat `bubble-event` 已接监听；layout-right-aside 插槽接入位留注释，本期不实现 |
| 红线：App.vue / 后端 / 依赖 | PASS | 本轮未改 `src/App.vue`、后端、根 `package.json`、`pnpm-lock.yaml`；未新增 npm 依赖 |
| 空白错误 | PASS | `git diff --check` 无错误 |

## 2. 类型检查

- 完整 `vue-tsc` 在仓库根运行超过 12 分钟未完成，已停止，不能作为通过证据。
- 改用聚焦 `tsconfig` 对本次新增/改造文件运行 `vue-tsc --noEmit`：
  - 新增 `useWebmcpChatRuntime.ts`、`genuiBubbleRenderers.ts`、`views/chat/index.vue`：**0 条自身类型错误**。
  - 输出中的错误全部来自传递依赖：vendored chat/components（`Array.prototype.at`、`useScrollOptions.observe`、MCP SDK 类型缺失等）、`next-sdk` 既有导出缺失、`@/mcp-servers` 既有类型问题与 store 模型既有告警。
  - `TinyRobotChat.vue` 仅出现既有模板/SDK 告警，无新增渲染器工厂引用相关错误。
- 临时聚焦配置已删除，未留在仓库中。

## 3. 生产构建

- 首轮 `pnpm build:web`：Rollup 报 `Cannot resolve "@modelcontextprotocol/sdk/client"`。
  - 根因：从 `@opentiny/tiny-robot-chat` 包桶导入会连带加载 `useChatRuntime`，它引用未安装的 MCP SDK。
  - 修复：`useWebmcpChatRuntime.ts` 与 `views/chat/index.vue` 改为直接引用 vendored chat 内部入口，只用 `useChatRuntimeFromConversation` / `errorStatePlugin` / `TrChat`，不加载包桶里的 `useChatRuntime`。Vite/TS 的精确 alias 仍保留。
- 第二轮：相对路径层级写错，报 `errorStatePlugin` 无法解析；已改为 `../../../../../../lib/tiny-robot/...`。
- 第三轮：Vite 报 vendored `packages/svgs/tsconfig.json` 的 `extends: @vue/tsconfig/tsconfig.dom.json` 无法解析；已移除该 `extends` 行（其余 compilerOptions 保留，`lib` 已含 dom/es2022），未新增依赖。
- 修正后多次运行 `pnpm build:web` / 直接 Vite 构建，均在 `transforming...` 阶段超过 10 分钟未完成；当前开发沙箱还会在构建链路中拦截 `wmic.exe`。因此**本环境不能给出构建 PASS 证据**，需用户本地重跑确认。

## 4. GenUI 专项脚本

命令：`python apps/agentskills-runtime/.codeartsdoer/specs/opentiny_version_sync/genui-runtime-check.py`

结果：**38/42 PASS，4 FAIL**。4 项 FAIL 均为本任务预期差异或脚本口径限制，非 GenUI 消费链回退：

1. `B 未触碰 / next-remoter 本轮无改动`：本任务按需求明确修改 `TinyRobotChat.vue` 与新增适配层文件。
2. `B 未触碰 / vite.config.base.ts 本轮无改动`：本任务按设计新增 chat 精确 alias。
3. `D import 解析`：其中 2 条为新增 `@opentiny/tiny-robot-chat` 裸包导入，脚本只按 `node_modules` 解析，未识别 Vite/TS alias；另 1 条 `@opentiny/vue-tooltip` 来自既有 `useMessageRoles.ts`，非本轮引入。
4. `G GenUI 两条 contentRendererMatches 仍在`：渲染器已按 T-13 抽到共享模块，原文件中不再保留内联 match 定义，脚本断言口径已过时。

结论：GenUI 活跃消费面（`npm @opentiny/genui-sdk-*@1.4.0` + `next-remoter` 实装）、三条 genui alias 停用、0.5.1 kit 锁均未破坏；脚本不做修改以免掩盖真实回归。

## 5. 待回传 / 遗留项（2026-11-17 复核）

- **已闭环**：T-17 用户本地人工编译 + 运行成功；T-19 主功能与 GenUI 动态结果展示正常（见文首回填表）。
- **转遗留跟踪**（详见 `tasks.md`「遗留事项与待完善清单」）：
  - L-01：T-19 四档逐项 / 6 类出卡 / action 回传 / 双入口一致 / SSE 异常 / spec §4.1/§4.2 指标补测。
  - L-02：MCP 自定义 adapter 工具发现 / 调用运行时实测。
  - L-03：入口 A `store.toolCallResults` 工具结果注入等价性核实。
  - L-04：专项脚本 4 项 FAIL 的上游断言口径更新（不得改业务代码凑 PASS）。
  - L-05（P1 既有缺陷）：入口 B `ChatRemoter.vue` `registerTool` → `tools/register`，另立 SDD。
  - L-06：vendored `packages/svgs/tsconfig.json` 的 `extends` 移除，上游同步时回归。
  - L-07：完整 `vue-tsc --noEmit` 全量检查补跑。
  - L-08：工具确认卡片 / `ui.extensions.tabs`，本期按闸口不做、仅留接入位。
  - L-09：绕开 chat 包桶的内部路径引用，上游升级时回归。
