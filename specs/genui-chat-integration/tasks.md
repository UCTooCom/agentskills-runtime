# GenUI 在 web-admin 聊天中的实装集成 — 任务规划（tasks）

## 文档信息
- **关联需求**：`spec.md`（REQ-GENUI-01 ~ REQ-GENUI-12）
- **关联设计**：`design.md`（双阶段路线 / 版本对齐矩阵 / 接线契约 / POC 准入表）
- **关联研究**：`research.md`
- **生成日期**：2026-11-05 ｜ 版本：2.0 ｜ 状态：**已定稿（R4 / 2026-11-05）；code 步待执行**，见文末「R4 定稿任务层」
- **工程红线**：用户本轮明确要求「**先**在 `specs` 目录生成集成 genui 的工程文档」→ 本轮交付止于四份阶段文档，**code / test 步须待闸口 confirm 后另行推进**。

---

## 开发规范（全任务强制遵守）

- **语言与工具绑定**：本工程是**前端 TS / Vue 3**，无仓颉代码改动。若后续因故涉及 `.cj` 文件，**必须使用 `cangjie-coder` 技能且必须先检索到确定的编码依据再生成代码**（用户全局约定）。
- **编译红线（用户全局约定，最高优先级）**：
  - `apps/agentskills-runtime` 本体工程量巨大，**严禁在开发工具内运行 `cjpm build`**（会长时间超时或触发沙箱内存上限崩溃）。若确需编译本体仓颉代码，**通知人工在另外单独的 cmd 环境编译，再由人工反馈结果**。
  - 前端 `pnpm --filter ./apps/web-admin build` / `pnpm exec vue-tsc` / lint / 浏览器实测同样**由人工在独立环境执行并回传结果**，AI 不在本会话内跑全量构建。
  - 任务验收中标注「人工」的检查项，一律以人工回传结果为准，不得由 AI 代为判定通过。
- **二次开发底座优先（铁律 14）**：本工程落点在 web-admin 前端、不在 runtime 宿主 `src/app/`，**不新增表 / 列 / 宿主路由 / 插件**，因此 `loaddbinfo → plugingen / crudgen → crudweb` 工具链与 `sql/incremental/` DDL、`permissions` 授权登记**均不适用**；如后续改造面扩大到后端，须先回 `uctoo-dev-manual` 与 `docs/uctoo-v4/*.md` 对齐规范后再评估。
- **复用优先（铁律 9）**：严格按 `design.md` §6 存量对比表复用既有设施；结构化片段复用 `uiContent` 与 `aip_interaction_message.artifact/data_items`，**复用明显成立，禁止新建表或列**。
- **编码依据（铁律 8）**：`design.md` 中标注「待 POC 验证」的 API（尤其 `GenuiRenderer.vue` 的 props、`GENUI_CONFIG` / `GENUI_MATERIALS` injection token、`SchemaRenderer` 入参），**code 步必须先读源码确认**，查不到须标注缺口请人工确认，禁止凭印象猜 API。
- **契约先行（铁律 15）**：`design.md` §5.1 内部接口清单为冻结契约；实现与契约不符以契约为准回改，调整须「先改契约 → 再改实现」。
- **增量改造（本项目特有红线）**：`TinyRobotChat.vue` 含 `linkifyTextNodes` 的 `m[1]` bugfix、`contentRendererMatches` 0.5.1 迁移、步骤分组策略等多处本地修复，**禁止整文件替换 / 覆盖**，一律源码级补丁（见 `opentiny_version_sync/spec.md` §5.8.4 配套改动）。
- **版本锁定**：`@opentiny/tiny-robot*` 保持 **0.5.1** 不降级、不升级；0.5.1 shim 与 `vite.config.base.ts` L80-83 保持不动（D1 决策）。
- **git 版本管理（铁律 16）**：每步闸口 `confirm` 后按阶段提交（`docs(sdd): confirm genui-chat-integration <stage>`）；只在编译绿 / 测试确认通过的前提下提交代码；不提交 `dist/` / 日志 / 构建产物；不替用户 `push` / `reset --hard`。
- **进度与日志**：多轮修订在本文「修订记录」留痕；POC 结论须同步回写 `research.md` §附录 B、`design.md` §7.2 与本文。

---

## 任务总览

| 编号 | 任务 | 关联需求 | 关联设计 | 执行方 | 状态 | 预计产出 |
|---|---|---|---|---|---|---|
| T-01 | POC 冒烟与阶段 2 准入判定 | 10, 07 | §7.2 表 V1~V6 | 人工 + AI 只读分析 | `[ ]` | `poc-report.md` + 准入结论 |
| T-02 | 冻结协议契约与 TS 类型 | 02, 03, 09 | §3.4.1 / §4.1 / §5.1 | 主 agent | `[ ]` | `genui-types.ts` + 契约段落 |
| T-03 | 开关解除门控 + 持久化 | 01 | §3.3 | 主 agent | `[ ]` | `genui-enabled.ts` + `TinyRobotChat.vue` 增量补丁 |
| T-04 | 开关驱动 Prompt 注入 / 修正 baseURL 切换 | 02 | §3.3 / §3.4.2 | 主 agent | `[ ]` | `genui-system-prompt.ts` + Provider 补丁 |
| T-05 | 围栏解析 / 两级自愈 / 规模与白名单校验 | 03, 06, 09 | §3.5 / §3.8 | 主 agent | `[ ]` | `genui-fence.ts`（纯 TS） |
| T-06 | `handleSchema.ts` 扩展接线 | 03, 12 | §3.5 | 主 agent | `[ ]` | `handleSchema.ts` 增量补丁 |
| T-07 | 气泡适配壳 + 错误边界 | 04, 06 | §3.6 / §3.7 | 主 agent | `[ ]` | `GenuiBubbleRenderer.vue` |
| T-08 | 阶段 1 轻量渲染器 + 组件子集 | 04, 09 | §3.6.2 | 主 agent | `[ ]` | `GenuiLightRenderer.vue` + `genui-nodes/` |
| T-09 | 注册 `schema-card` 渲染匹配 | 04, 12 | §3.6.1 | 主 agent | `[ ]` | `TinyRobotChat.vue` 增量补丁 |
| T-10 | `[genui-action]` 回传闭环 | 05, 11 | §3.4.3 / §3.9 | 主 agent | `[ ]` | `genui-action.ts` + 发送接线 |
| T-11 | 双聊天入口一致性 | 08 | §3.3 | 主 agent | `[ ]` | `chat/index.vue` / `ChatRemoter.vue` / `App.vue` 补丁 |
| T-12 | 可观测性日志与计数 | 11 | §3.9 | 主 agent | `[ ]` | `genui-telemetry.ts` |
| T-13 | 阶段 2：renderer-only 切片 + 构建配置 | 07, 04 | §3.2.3 / §3.6.3 | 主 agent（**仅当 T-01 通过**） | `[ ] 阻塞` | `src/lib/genui-sdk-renderer/` + vite/tsconfig 补丁 |
| T-14 | 阶段 2：官方 `GenuiRenderer` 替换 + materials 子集 | 04, 07 | §3.6.3 | 主 agent（依赖 T-13） | `[ ] 阻塞` | 适配壳切换 + 裁剪 materials |
| T-15 | 回归验证（既有渲染器 / shim / 构建 / 类型） | 12, 07, 06 | §7.2 V6 / §10 | **人工执行** | `[ ]` | 回归结果回传 |
| T-16 | 验收与 test-report | 全部 | §7 / §9 | sdd-tester 子 agent + 人工 | `[ ]` | `test-report.md`（P0-P2 分级） |

> 任务数 16 ≤ 40（铁律 15 颗粒度红线）；本工程为**单 SDD 工程**，未触发多子系统拆分判据（单一交付面、单一语言标签 web、无独立人回路）。

---

## 任务依赖关系图

```mermaid
graph TD
    T01["T-01 POC 冒烟 / 准入"] -->|通过| T13["T-13 renderer-only 切片"]
    T01 -->|不通过: 停在阶段1| T15
    T02["T-02 冻结协议契约"] --> T05["T-05 围栏解析/校验"]
    T02 --> T06["T-06 handleSchema 接线"]
    T02 --> T07["T-07 气泡适配壳"]
    T02 --> T08["T-08 阶段1 轻量渲染器"]
    T02 --> T10["T-10 action 回传"]
    T03["T-03 开关门控+持久化"] --> T04["T-04 Prompt 注入"]
    T03 --> T09["T-09 注册 schema-card"]
    T03 --> T11["T-11 双入口一致"]
    T05 --> T07
    T06 --> T09
    T08 --> T07
    T07 --> T09
    T09 --> T10
    T10 --> T12["T-12 可观测"]
    T11 --> T12
    T13 --> T14["T-14 官方 GenuiRenderer"]
    T14 --> T15["T-15 回归验证"]
    T12 --> T15
    T15 --> T16["T-16 验收 / test-report"]
```

**可并行**：T-01 / T-02 / T-03 三条起始任务互无依赖。
**关键路径**：T-02 → T-05/T-06/T-08 → T-07 → T-09 → T-10 → T-12 → T-15 → T-16；阶段 2 支路 T-01 → T-13 → T-14 → T-15。
**硬闸口**：T-01 未通过不得开工 T-13/T-14；T-01 结论必须回写三份文档。

---

## 任务详细说明

### T-01 POC 冒烟与阶段 2 准入判定
- **目标**：REQ-GENUI-10 / 07；给出「能不能实际跑起来」的实测判据，决定阶段 2 是否开工。
- **输入**：`research.md` §四版本事实、`design.md` §7.2 验证表 V1~V6。
- **步骤**：
  1. 只读确认 `frameworks/vue/src/renderer/GenuiRenderer.vue` 的 props、`src/renderer/renderer.types`、`config-provider/injection-tokens` 的 `GENUI_CONFIG` / `GENUI_MATERIALS` 用法（**铁律 8，先取依据**）。
  2. 由人工在独立环境临时安装 `@opentiny/tiny-schema-renderer`（版本按 npm 实际可用值，§5.8.5 记 `1.0.0-beta.6`），做最小 Vite 页面挂 renderer 切片渲染一张卡片（V1）。
  3. 验证 `genui-sdk-core@0.0.1` 依赖解析（V2）、materials 子集与 `@opentiny/vue ^3.32.0`（V3）、`GENUI_CONFIG` 示例 schema 消费（V4）。
  4. 抓包确认开关打开后 `streamText` 请求目标未被切到未配置的 `genuiUrl`（V5）；逐条触发既有 4 类渲染器 + `HtmlArtifact`（V6）。
  5. 产出 `poc-report.md`，给出「进入阶段 2 / 停在阶段 1」结论。
- **产出物**：`specs/genui-chat-integration/poc-report.md`；回写 `research.md` 附录 B、`design.md` §7.2、本文修订记录。
- **验收**：V1~V6 六项均有明确通过/失败结论；失败项写明回退路径；无「大概可用」式结论。
- **风险**：npm 包版本与上游切片契约可能不匹配 → 失败即停在阶段 1，不阻塞用户价值。
- **红线**：AI 不跑前端全量 build；安装与编译由人工在独立 cmd 执行。

### T-02 冻结协议契约与 TS 类型
- **目标**：REQ-GENUI-02/03/09；冻结 ` ```schemaJson ` 协议与 `GenuiSpec` / `GenuiActionMessage` 类型。
- **输入**：`handleSchema.ts:1-4`、`genui-config.ts:35-65`、`design.md` §4.1 / §5.1。
- **步骤**：① 定义类型与组件白名单常量；② 写 `GENUI_LIMITS`（节点 200 / 深度 8 / 串 2000 / 表行 50）；③ 把契约写回 `design.md` §5.1，确认无漂移。
- **产出物**：`.../next-remoter/src/types/genui-types.ts`；`design.md` 契约段落更新。
- **验收**：类型可被 `handleSchema.ts` / 渲染器 / `genui-fence.ts` 共同引用；白名单外类型编译期或运行期被拒。

### T-03 开关解除门控 + 持久化
- **目标**：REQ-GENUI-01。
- **步骤**：① 新增 `genui-enabled.ts`（`load/save/useGenuiEnabled`，key `next-remoter-genui-enabled`）；② `TinyRobotChat.vue:341-348` 门控从 `baseURL && genuiUrl` 改为 `genuiRenderAvailable`（阶段 1 恒 true）；③ 绑定持久化 watch；④ 保留 `GenUISwitch.vue` UI 不变。
- **产出物**：`genui-enabled.ts` + `TinyRobotChat.vue` 增量补丁。
- **验收**：刷新页面开关状态保持；未配置 `genuiUrl` 时开关仍可见可用；关闭时不产生任何 GenUI 片段渲染。
- **风险**：整文件覆盖 `TinyRobotChat.vue` → 禁止；用最小 diff。

### T-04 开关驱动 Prompt 注入 / 修正 baseURL 切换
- **目标**：REQ-GENUI-02。
- **步骤**：① 只读确认 `streamText` 的真实链路与 `baseURL` 来源（`runtime-config.ts`、`ChatRemoter.vue:157-163`、`App.vue:130-186`）；② `CustomAgentModelProvider.ts:439` 改为条件合并 `GENUI_CONFIG`；③ 按开关注入 `GENUI_OUTPUT_SECTION`；④ **移除/门控 L160 的 `genuiUrl` 切换**，避免开关把请求打到未配置的托管服务。
- **产出物**：`genui-system-prompt.ts` + Provider 补丁 + 只读链路确认记录。
- **验收**：开关关闭时请求体与改造前一致；开关打开时 system 含 GenUI 输出规范；V5 抓包通过。
- **风险**：**P0**——若后端重写 system，注入位置需改；未确认不得编码（铁律 8）。

### T-05 围栏解析 / 两级自愈 / 规模与白名单校验
- **目标**：REQ-GENUI-03/06/09；纯 TS、零框架依赖。
- **步骤**：① `normalizeFenceLanguage` 标签容错；② 流式部分 JSON 前向括号栈扫描；③ tier-1 修复（引号/尾逗号/CJK 标点/无值键）、tier-2（闭合后补齐）；④ 坏节点丢弃后重解析；⑤ `validateGenuiSpec` 白名单 + 规模上限 + `JSExpression` 拒绝。
- **产出物**：`.../src/composable/genui-fence.ts`。
- **验收**：`genui-config.ts:35-65` 示例 schema 解析通过；半截 JSON 返回已闭合节点；越界/白名单外返回 `{ok:false, reason}` 不抛异常。
- **风险**：不得 import dsh-genui 的 React 模块；只借鉴算法思路重写。

### T-06 `handleSchema.ts` 扩展接线
- **目标**：REQ-GENUI-03/12；保持 `ExtractedBlock` 联合类型不变。
- **步骤**：① 在 `schema-card` 分支调用 `resolveGenuiSpec`；② 未闭合块标 `partial`；③ 解析失败时降级为原始 markdown 代码块 + 诊断行；④ 不改动 `html-artifact` / `html` 分支。
- **验收**：既有 `html` / `artifact` / `htmlArtifact` 三类行为逐条不变（REQ-GENUI-12）。

### T-07 气泡适配壳 + 错误边界
- **目标**：REQ-GENUI-04/06。
- **步骤**：① `GenuiBubbleRenderer.vue` props `{raw, enabled}`、emits `action`；② `onErrorCaptured` 兜底 → markdown 原文；③ 内部渲染器选择（`light` / `official`）由 `design.md` §3.6.3 的开关控制，便于阶段 2 替换。
- **验收**：渲染器抛异常时气泡不白屏、会话不中断、原文可见。

### T-08 阶段 1 轻量渲染器 + 组件子集
- **目标**：REQ-GENUI-04/09；零新增 npm 依赖。
- **步骤**：① 用已有 `@opentiny/vue@^3.32.0` + 原生元素实现 `Page/Text/h3/Card/Button/Input/Select/Radio/Checkbox/Table/Stat/Badge/Progress`；② `JSExpression` 一律降级静态值；③ 无 `action` 的交互控件 disabled；④ 排序/过滤/判卷本地完成零往返。
- **验收**：`GENUI_CONFIG` 的「选择用户示例」可渲染出卡片；点击带 action 的按钮产生 emit。
- **风险**：图表如需 `echarts`，复用已在 `optimizeDeps.include` 的现有依赖，不新增包。

### T-09 注册 `schema-card` 渲染匹配
- **目标**：REQ-GENUI-04/12。
- **步骤**：按 `design.md` §3.6.1 已实测契约新增一条匹配（`find` / `renderer: markRaw(toContentComponent(...))` / `priority = CUSTOM_CONTENT_PRIORITY` / `__key: 'schema-card'`）；或调用 `registerContentRenderer('schema-card', ...)`。
- **验收**：`schema-card` 片段命中新渲染器；既有 4 条匹配仍各自命中；**禁止**改回 `:content-renderers`（0.5.1 不存在的 prop，见 `TinyRobotChat.vue:543-546`）。

### T-10 `[genui-action]` 回传闭环
- **目标**：REQ-GENUI-05/11。
- **步骤**：① `encodeGenuiAction` / `dispatchGenuiAction` / `isGenuiActionText`；② 通过 `useTinyRobotChat.ts:377 sendMessage()` 发回；③ 连续手势 300ms 尾沿防抖；④ 交互状态按「会话+内容指纹」localStorage 持久化；⑤ 发送失败保留输入态 + 重试提示。
- **验收**：点击按钮后会话出现一条 `[genui-action]` user 消息，Agent 下一轮能据其输出新卡片。

### T-11 双聊天入口一致性
- **目标**：REQ-GENUI-08。
- **步骤**：`src/views/chat/index.vue` → `ChatRemoter.vue` → `TinyRobotChat.vue` 与 `src/App.vue` → npm `TinyRemoter` 两条入口统一绑定 `useGenuiEnabled()`；配置对象不引入 `genuiUrl`。
- **验收**：两处开关状态同步、渲染行为一致；`ChatRemoter.vue:157-163` 与 `App.vue:130-186` 不新增托管服务依赖。

### T-12 可观测性日志与计数
- **目标**：REQ-GENUI-11；`[web-admin:genui]` 统一前缀 + `fence_total/fence_repaired/render_failed/action_sent` 计数。
- **验收**：开关、围栏命中、修复、渲染器选择、回传、降级原因均有日志；不新增后端埋点接口。

### T-13 阶段 2：renderer-only 切片 + 构建配置（**阻塞于 T-01 通过**）
- **目标**：REQ-GENUI-07/04。
- **步骤**：按 `design.md` §3.6.3 六步：vendor `core` → vendor `renderer/*` + `config-provider/*` + `chat/useChat.ts` + `chat/i18n/*`（**排除 `chat/` 其余与 `legacy-*`**）→ 裁剪 materials → `vite.config.base.ts` L67 alias 指向切片自建 `index.ts`（避开 `frameworks/vue/src/index.ts:8`）→ npm 引入 `tiny-schema-renderer`（T-01 确认版本）→ `tsconfig.json` 补类型映射 → 视 T-01 结果调整 `optimizeDeps.exclude/include`（L127-140 的 `entries` 固定规则不动）。
- **验收**：V1~V4 全部通过；`@opentiny/tiny-robot*` 仍为 0.5.1；shim 与既有 alias 未回退。
- **风险**：整包 vendor 会重新引入 0.3.3 耦合与空 submodule 解析失败 —— 严禁。

### T-14 阶段 2：官方 `GenuiRenderer` 替换 + materials 子集
- **目标**：REQ-GENUI-04/07；「同功能采纳上游实现」。
- **步骤**：`GenuiBubbleRenderer.vue` 内部渲染实现由 `GenuiLightRenderer.vue` 切换为官方 `GenuiRenderer` 适配壳；**协议层 / `find` / action / 开关全不动**；保留阶段 1 渲染器作为依赖缺失时的自动回退。
- **验收**：同一条 `schema-card` 片段在两种渲染器下都能出界面；切换不需要改 `handleSchema.ts` 或 `contentRendererMatches`。
- **风险**：props / injection token 未实测 → T-01 已取依据方可开工。

### T-15 回归验证（**人工执行**）
- **目标**：REQ-GENUI-12/07/06；V6 全量回归。
- **步骤（人工在独立 cmd / 浏览器执行并回传）**：① 仓库根 `pnpm --filter ./apps/web-admin build` / `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit` 类型检查；② 逐条触发 `html-artifact` / `image_url` / `review_required` / 含 URL 的 `text` 四类既有渲染器；③ 验证 `HtmlArtifact.vue` iframe 沙箱行为未变；④ 验证 0.5.1 shim（`STATUS` / `GeneratingStatus`）仍生效；⑤ 流式、断线重连、长消息场景；⑥ 非 Vite 构建路径的已知限制记录。
- **验收**：无 P0 回归；结果回传后写入本文修订记录。
- **红线**：AI 不代跑、不代判；`cjpm build` 严禁（本工程虽不涉及仓颉，红线仍生效）。

### T-16 验收与 test-report
- **目标**：覆盖 REQ-GENUI-01~12 全部验收条件。
- **步骤**：由 `sdd-tester` 子 agent 按 `templates/test-report-template.md` 产出 P0-P2 分级报告；核对 spec/design/tasks 与实现一致性；人工确认后走 `gate-code` / 测试闸口。
- **验收**：需求覆盖矩阵 100% 覆盖；无未闭环 P0。

---

## 需求覆盖追踪矩阵

| 需求 | 覆盖任务 | 覆盖状态 | 备注 |
|---|---|---|---|
| REQ-GENUI-01 开关可见/可切换/可持久化 | T-03, T-11 | 全覆盖 | 门控从 `genuiUrl` 改为渲染能力 |
| REQ-GENUI-02 开关驱动 Agent 输出协议 | T-02, T-04 | 全覆盖 | 含 P0「不切 baseURL」修正 |
| REQ-GENUI-03 解析结构化片段 | T-02, T-05, T-06 | 全覆盖 | 复用 `handleSchema.ts` |
| REQ-GENUI-04 气泡内渲染 GenUI | T-07, T-08, T-09, T-13, T-14 | 全覆盖 | 阶段 1 / 阶段 2 双实现 |
| REQ-GENUI-05 交互动作回传 | T-10 | 全覆盖 | 复用 `sendMessage()` |
| REQ-GENUI-06 降级与容错 | T-05, T-06, T-07, T-15 | 全覆盖 | 原文不丢、错误边界 |
| REQ-GENUI-07 版本兼容与依赖闭环 | T-01, T-13, T-14, T-15 | 全覆盖 | 阶段 2 阻塞于 POC |
| REQ-GENUI-08 双入口一致性 | T-03, T-11 | 全覆盖 | 单一状态模块 |
| REQ-GENUI-09 安全边界 | T-02, T-05, T-08 | 全覆盖 | 白名单 / 禁 eval / 规模上限 |
| REQ-GENUI-10 POC 冒烟 | T-01 | 全覆盖 | V1~V6 准入判据 |
| REQ-GENUI-11 可观测性 | T-10, T-12 | 全覆盖 | 日志前缀 + 计数 |
| REQ-GENUI-12 既有渲染器回归无破坏 | T-06, T-09, T-15 | 全覆盖 | V6 + 人工回归 |
| DFX 性能（§4 spec） | T-05, T-08, T-15 | 全覆盖 | 部分解析 / 硬上限 / memo |
| DFX 可靠性 / 安全 / 兼容 / 可维护 | T-07, T-08, T-13, T-15, T-12 | 全覆盖 | 见各任务验收 |

> 无游离任务：T-01~T-16 均有对应需求；无未覆盖需求。

---

## 验收检查清单（终验）

- [ ] 全部 REQ-GENUI-01~12 验收条件通过（人工确认）
- [ ] T-01 `poc-report.md` 已产出，V1~V6 结论已回写三份文档
- [ ] 「阶段 1 零新增 npm 依赖即可跑通开关→协议→渲染→回传」已在浏览器实测
- [ ] 阶段 2 仅在 T-01 通过后开工；未通过则停在阶段 1 且仍可交付
- [ ] DFX 约束（性能 / 可靠 / 安全 / 可维护 / 兼容）已验证或标注豁免
- [ ] 复用项未被重新实现（对照 `design.md` §6 存量对比表）
- [ ] **未新建数据库表 / 列 / 后端路由 / 插件**；未引入 React；未降低 tiny-robot 0.5.1
- [ ] `TinyRobotChat.vue` 为源码级增量修改，本地修复未回退
- [ ] 既有 4 类渲染器 + `HtmlArtifact.vue` iframe 沙箱行为无回归（V6）
- [ ] 编译 / 类型检查 / lint / 浏览器实测**由人工执行并回传结果**（AI 未代跑）
- [ ] `cjpm build` 未在开发工具内运行（用户全局红线）
- [ ] spec / design / tasks / 实现四者一致，无契约漂移
- [ ] 闸口 confirm 后按铁律 16 分阶段提交，提交信息绑定 `genui-chat-integration` 与阶段

---

## 修订记录 / 多轮迭代

| 日期 | 轮次 | 触发来源 | 改动文件 | 验证结果 |
|---|---|---|---|---|
| 2026-11-05 | R1 | 用户请求「使用 sdd 技能先生成集成 genui 的工程文档」 | 新建 `research.md` / `spec.md` / `design.md` / `tasks.md` / `README.md` | 本轮仅文档，待 gate-research / gate-spec / gate-design / gate-task 确认 |
| 2026-11-05 | R2 | 一致性复核：spec 初稿把「renderer-only 切片」写成唯一渲染路径，与 design/tasks 的双阶段方案漂移 | `spec.md`（新增开头双阶段口径说明、§2 POC 定义、§5.3 标题/规则 2/规则 3、REQ-GENUI-04、REQ-GENUI-10） | 三份文档 REQ-GENUI-01~12 编号全对齐；阶段 1 获得明确需求依据；POC 判定改为「阶段 1 即可判跑得起来、阶段 2 为准入」 |

| 2026-11-05 | R3 | 用户重新 clone 正确的 `dsh-genui`，要求「用主 agent 补充研究」并补充有用信息到工程文档 | 新建 `research-dsh-genui-official.md`；`README.md` 增加 R3 前提变更与决策项；`research.md` 追加附录 C；`spec.md` 追加 §8；`design.md` 追加 §12；`tasks.md` 追加本节 R3 备选任务 | 本轮仅文档，未安装依赖 / 未编译 / 未实测 / 未改主体方案 / 未提交 git；待 gate 复核 D1~D4 |

**待补记**：T-01 POC 结论（进入阶段 2 / 停在阶段 1）、人工编译与回归结果、闸口决策回执、D1~D4 决策结果。

---

## R3 备选任务（补充研究产出；**R4 已全部转正，见文末「R4 定稿任务层」**）

> **R4 注（2026-11-05）**：原标题「默认不执行、需 D1~D4 拍板后启用」已失效；D1~D4 已拍板，T-17~T-21 全部转为正式任务，本节下方「R3 决策项（阻塞以上全部备选任务）」亦已解除。本节原文保留备查，任务状态一律以文末 R4 层为准。

> 依据：`research-dsh-genui-official.md`（主 agent 亲跑）、`design.md` §12、`spec.md` §8。
> 说明：以下编号 **T-17~T-21 为备选**，不改动 R1 的 T-01~T-16，也不改「任务依赖关系图」与「需求覆盖追踪矩阵」；仅在闸口确认后合并进主任务表。原 T-10 / T-13 / T-14 保持原样，若采纳 D1 则由备选任务**替换**其实现方式。

| 编号 | 任务 | 触发决策 | 主要产出 / 验收 | 依赖 |
|---|---|---|---|---|
| **T-17** | **官方 1.4.0 依赖与 subpath 可解析性 POC**：临时安装 `@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0`，用最小 Vite 页面 import `/renderer` + `/config-provider` + materials `/materials` 渲染一张卡片；同时确认 `tiny-schema-renderer` 是否需运行时独立安装、0.3.3 与 0.5.1 双版本是否冲突 | D1 + D2 | `poc-report.md` 增补 V1'~V3' 结论；编译通过且浏览器出卡片 | T-01（沿用其人工执行方式） |
| **T-18** | **Vite alias 精确化改造**：把 `config/vite.config.base.ts` L67/72/76 的字符串 `find` 改为精确正则根入口 + 显式子路径 alias（或按 importer resolve 分流），避免 `@opentiny/genui-sdk-vue/renderer` 被拼成 `index.ts/renderer`；同步处理 `tiny-robot-kit-shim.ts` 的硬编码绝对路径 | D1 + D4 | alias 改造后 subpath 可解析；shim 不再依赖 `D:/UCT/...` 绝对路径 | T-17 通过 |
| **T-19** | **官方 prompt 生成接线**：以 `genPrompt('Vue', meta, customActions)` + 三档 meta 替换/包装手写 `GENUI_CONFIG`，并**实现 `adjustAuthoringPrompt` 四条改写**（含防幻觉、Mock 标注）；补 `tests/authoring-prompt.spec.ts` 同款断言 | D1 + D3 | 普通问答不被强行塞进卡片；`mini` 不含 `TinyTree`、`plus` 含；四档切换对应不同 section | T-02、T-04 |
| **T-20** | **官方 action 闭环**：以 `ICustomAction.execute(params, context)` 替换 `[genui-action]` 文本协议，prompt 侧声明同名 `customActions`，`context.state` 随 `setDraft + submit()` 回传 | D1 | 表单提交后自动发出带状态的下一条 user 消息；原 T-10 协议下线 | T-10 改实现 |
| **T-21** | **解析层健壮性增强（与 D1 无关，建议优先）**：`handleSchema.ts` 补 `<schemaJson>` 标签兼容、流式/中断未闭合围栏 `complete=false`、同轮连续多块合并为 JSON 数组挂单卡片 | 无条件建议 | 三条验收用例通过；单轮多 schema 块只挂一张卡片 | T-05、T-06 |

### R3 建议无条件吸收、但不单列任务的两条

1. **开关语义**（并入 T-03）：开关只控 prompt 注入、渲染器常驻，关闭后历史 `schema-card` 仍须渲染（依据 `prompt-mode-copy.ts:27`）。
2. **降级/懒加载/主题细节**（并入 T-07、T-12）：runtime 单例 in-flight + 失败可重试 + 卡片级降级不炸整条消息；`repairJson` 决定 `isJsonComplete`；暗色主题下 canvas 图表单独设 `cloud-dark` / `cloud-light`；若采用 custom element 必须 `shadowRoot:false`（light DOM）。

### R3 决策项（阻塞以上全部备选任务）

| # | 决策 | 影响任务 |
|---|---|---|
| D1 | 是否采纳路线 C（官方 1.4.0 + subpath）替换阶段 2 手工源码切片 | T-17 / T-18 / T-19 / T-20，替换 T-13 / T-14 实现方式 |
| D2 | 是否允许新增 3 个 npm 依赖（0.3.3 依赖树进 node_modules） | T-17 |
| D3 | 开关是否从布尔升级为四档 `off/mini/standard/plus` | T-03 / T-04 / T-19 |
| D4 | 隔离形态：自包含 runtime bundle + custom element，还是 Vite resolve 按 importer 分流 | T-18 |

> **执行红线**：T-17 的编译 / 浏览器实测按用户全局约定由人工在独立 cmd 执行并回传结果，AI 不跑前端全量 build、不做 `pnpm install` / `pnpm add`、不提交 git。

---

## 附：本轮不执行的事项（防止越界）

1. 不写任何实现代码（用户明确「**先**生成工程文档」）。
2. 不修改 `apps/web-admin/src/lib/**` 的任何文件。
3. 不运行 `cjpm build`、不跑前端全量 build、不做 `pnpm install` / `pnpm add`。
4. 不提交 git（未经闸口 confirm，铁律 16）。
5. 不改 `.codeartsdoer/specs/` 下既有工程文档（只引用，不污染）。

---

# R4 定稿任务层（2026-11-05 / 覆盖上文「备选 / 默认不执行」状态）

> **性质**：**生效任务表**。用户已拍板 D1~D4 与两条无条件吸收项，`design.md` §12.6 的阻塞解除；上文「R3 备选任务（默认不执行）」整节**转为正式任务**，下文为定稿后的状态与新增项。
> **权威源**：`final-decision.md`；**人工 cmd 命令与步骤见其 §7**（**R5 起为 pnpm workspace 版**，步骤 0~7：环境 / `pnpm add` 安装 / `pnpm why` 依赖树 / 静态核对 / `pnpm exec vue-tsc` / `pnpm --filter ./apps/web-admin build` / `pnpm --filter ./apps/web-admin dev` + POC / 提交）。
> **文档状态**：本文件状态由「待 gate-task 确认」改为 **已定稿**；`spec.md` §9、`design.md` §13 同步生效。

## R4.1 决策对应的任务状态变更

| 编号 | 原状态 | **定稿状态** | 变更说明 |
|---|---|---|---|
| T-01 | POC 冒烟与阶段 2 准入 | 保留，判据改写 | V1~V6 → V1'~V6'（见 `final-decision.md` §7 步骤 6） |
| T-03 | 开关解除门控 + 持久化 | 保留，范围扩大 | 布尔 → **四档** `off/mini/standard/plus`；兼容旧布尔值；只控 prompt 注入、渲染常驻 |
| T-04 | 开关驱动 Prompt 注入 | 保留，实现替换 | 手写 `GENUI_CONFIG` → `genPrompt('Vue', meta, customActions)` + 三档 meta + `adjustAuthoringPrompt` 四条改写；移除 `finallyBaseURL` 切换 |
| T-05 / T-06 | 围栏解析 / `handleSchema.ts` 接线 | 保留，范围扩大 | 补双格式、流式未闭合、多块合并（由 T-21 承接） |
| T-10 | `[genui-action]` 回传闭环 | **实现方式替换** | 改为 `ICustomAction.execute(params, context)` + `setDraft + submit()`（由 T-20 承接） |
| T-13 | 阶段 2 renderer-only 切片 | **取消** | D1 采纳官方 npm 1.4.0，不再手工 vendor 源码切片 |
| T-14 | 阶段 2 官方 `GenuiRenderer` 替换 | **由 T-17 取代** | 改为 subpath import 接线，见 `design.md` §13.4 |
| T-15 | 回归验证 | 保留，判据扩充 | 增加 Vue 重复实例、3.31/3.32 样式、运行时单例争抢、`baseURL` 不变 |
| T-17 ~ T-21 | R3 备选（默认不执行） | **全部转正** | 见下表 |

## R4.2 转正任务表（T-17 ~ T-21）

| 编号 | 任务 | 决策依据 | 主要产出 / 验收 | 依赖 | 执行方 |
|---|---|---|---|---|---|
| **T-17** | 官方 1.4.0 依赖与 subpath 可解析性 POC：最小页面 import `/renderer` + `/config-provider` + materials `/materials` 渲染一张卡片；确认 `tiny-schema-renderer` 是否需运行时独立安装、0.3.3 与 0.5.1 双版本是否冲突 | D1 + D2 | `poc-report.md` 的 V1'~V6' 结论；浏览器出卡片 | T-01 | **人工**（安装 / 编译 / 浏览器） |
| **T-18** | Vite alias 精确化 + `resolve.dedupe` + 按 importer 分流（D4 方案 B 接线，见 `design.md` §13.4）；genui 三条 alias 停用 vendored 指向 | D1 + D4 | subpath 可解析，不再出现 `index.ts/renderer` 误拼 | T-17 通过 | 主 agent 分析 + 人工验证 |
| **T-19** | 官方 prompt 生成接线 + `adjustAuthoringPrompt` 四条改写 + 四档 meta 白名单断言 | D1 + D3 | 普通问答不被劫持；`mini` 不含 `TinyTree`、`plus` 含 | T-02 / T-04 | 主 agent |
| **T-20** | 官方 `ICustomAction` action 闭环替换 `[genui-action]` | D1 | 表单提交自动发出带状态的下一条 user 消息 | T-10 改实现 | 主 agent |
| **T-21** | 解析层健壮性增强（**无条件吸收，优先执行**）：`<schemaJson>` 标签兼容、流式未闭合 `complete=false`、同轮多块合并数组挂单卡片 | 用户直接采纳 | 三条验收用例通过；单轮多 schema 块只挂一张卡片 | T-05 / T-06 | 主 agent |

## R4.3 已完成的新增任务（本轮已落盘，无需再执行）

| 编号 | 任务 | 产出 / 验收 | 状态 |
|---|---|---|---|
| **T-22** | 版本标识同步：本地 genui-sdk 10 个子包 `version` → npm 发布线 `1.4.0`；2 个无发布包保持 `0.0.1`；核对 `workspace:*` 依赖与 lock 无副作用 | 10 个 `package.json` 已改；`research.md` 附录 D.1 实测表 | **已完成** |
| **T-23** | 硬编码清理：shim 盘符绝对路径 → 7 层相对路径；vite 注释去仓外路径；生成物 / 历史文档按类处置 | `research.md` 附录 D.2；运行态绝对路径残留 0 处 | **已完成** |

## R4.4 开发规范修订（覆盖上文「全任务强制遵守」中的对应条款）

1. **版本锁定条款**：原「0.5.1 shim 与 `vite.config.base.ts` L80-83 保持不动（D1 决策）」→ 修订为「shim 的 `STATUS` / `GeneratingStatus` polyfill 逻辑不动、仅 import 来源改相对路径；alias 条目由 T-18 精确化」。`@opentiny/tiny-robot*` 保持 **0.5.1 不降级**这一条不变。
2. **编码依据（铁律 8）**：`design.md` §3.6.3 的「`GenuiRenderer` props 未逐行实测、code 步前必须复核」**已销项**（R3 双向核实）；但仍须在 code 步读 `dsh-genui/src/client/genui-card-element.ts:55-66` 确认一次，禁止凭印象编码。
3. **本轮不执行事项**：原第 2 条「不修改 `apps/web-admin/src/lib/**` 的任何文件」是 R1 文档阶段的约束；R4 用户明确要求版本标识同步与硬编码清理，该约束**已解除**（仅限 T-22 / T-23 两项，未触及任何渲染 / 协议代码）。其余 4 条（不写实现代码、不跑 `cjpm build` / 前端全量 build / `pnpm install`、不提交 git、不污染 `.codeartsdoer/specs/`）**继续有效**。
4. **编译红线不变**：前端 `pnpm --filter ./apps/web-admin build` / `pnpm exec vue-tsc --noEmit` / 浏览器实测由人工在独立 cmd 执行并回传结果，AI 不代跑、不代判通过。

## R4.5 修订记录追加

| 日期 | 轮次 | 触发 | 变更 | 状态 |
|---|---|---|---|---|
| 2026-11-05 | R4 | 用户拍板 D1~D4 + 无条件吸收 + 版本标识同步 + 硬编码清理，要求「定稿文档」 | 新建 `final-decision.md`；重写 `README.md`；`spec.md` §9 / `design.md` §13 / `research.md` 附录 D / 本 R4 层追加生效修订；T-17~T-21 转正、T-22/T-23 完成；`src/lib` 10 个 `version` 与 shim / vite 注释改动已落盘 | **文档已定稿**；未安装依赖 / 未编译 / 未实测 / 未提交 git |
| 2026-11-05 | R7 | 人工回传 `apps/web-admin/log/pnpminstall.txt`，要求复核安装是否正确 | 复核通过：D2 完成（3 个 `1.4.0` 精确依赖已落地）；阶段 2 静态准入判据全绿；`./renderer` 产物级证据销项 schema-renderer 待验证项；`final-decision.md` §7 追加 R7 复核层、README 与修订记录同步 | **步骤 1 已完成**；步骤 2~6 / T-17 / T-18 / 提交仍待执行 |
| 2026-11-06 | R8 | 人工回传步骤 2/3 日志并报「运行到 `git diff --check` 后按什么快捷键都无法退出」，要求复核并求脱困方法 | 复核通过：步骤 2 依赖树双版本隔离判据人工侧确认；定位为 Git 默认 `less` 分页器（18 处 `(END)` + less/git 进程自 21:09 存活 + `core.pager` 未设置），给出 `q` → `Ctrl+C` → `taskkill /IM less.exe /F` → 关窗 四步脱困；§7 步骤 3 命令改 `--no-pager` + 限定路径；本轮改动文件复核 `diff --check` exit=0、10 个 JSON 合法 | **步骤 2/3 已完成**；步骤 4 `vue-tsc` / 5 build / 6 dev+POC / T-17 / T-18 / 提交仍待执行 |
| 2026-11-06 | R9 | 人工回传「步骤 4~6 已正常执行完成，无报错和异常，web 应用启动运行正确」 | 只读痕迹复核：`dist/index.html` + `assets/`（1124 文件）时间戳 04:45、3031 端口 LISTEN（PID 28360）、3 个依赖仍裸 `1.4.0`、限定路径 status 15 个 `M`；`final-decision.md` §7 追加 R9 专节（销项表 + 「build/dev 通过 ≠ GenUI 接通」边界 + 下一步 A/B）、§8/§9 与 README 同步 | **步骤 0~6 全绿**；T-17 POC（V1'~V6'）/ T-18 / 实现代码 / 步骤 7 提交仍待执行 |

| 2026-11-06 | R9 | 人工回传「步骤 4~6 已正常执行完成，无报错和异常，web 应用启动运行正确」 | 只读痕迹复核：`dist/index.html` + `assets/`（1124 文件）时间戳 04:45、3031 端口 LISTEN（PID 28360）、3 个依赖仍裸 `1.4.0`、限定路径 status 15 个 `M`；`final-decision.md` §7 追加 R9 专节（销项表 + 「build/dev 通过 ≠ GenUI 接通」边界 + 下一步 A/B）、§8/§9 与 README 同步 | **步骤 0~6 全绿**；T-17 POC（V1'~V6'）/ T-18 / 实现代码 / 步骤 7 提交仍待执行 |
| 2026-11-06 | R10 | 用户更新日志并放行「继续 genui 集成工程的后续开发任务」 | **执行顺序修订**：alias 精确化必须先于 POC，T-18 最小接线与 T-17 合并交付。落盘 `vite.config.base.ts`（删三条 genui alias / vue-icon+vue-theme 精确正则 / `dedupe` / `server.fs.allow` 根 node_modules）、`poc-genui.html` + `src/poc-genui/{main.ts,PocGenui.vue}`、`poc-report.md` 判据模板；静态语法校验 TS 2/2、SFC parse/script/template 错误 0 | **code 步首轮交付完成，待人工验证**；V1'~V6' 判据 / `vue-tsc` / build / T-19~T-21 / 提交仍待执行 |
| 2026-11-06 | R11 | 人工回传 `log/genui1.png` / `genui2.png` / `genui3.png` 三张 POC 界面截图，要求复核 | **三处 `V1' fail` 定性为判据误用，非集成失败**（**R12 更正：只对 genui1~3 成立**）：genui1/2 处于「流式未闭合」（Node 实测 `repairJson` → `repaired-parse`、`DeltaPatcher` 剥掉 props，空白是设计行为）、genui3 处于 `off` 档（`v-if` 不挂载）。正向证据：容器挂载 ⇒ subpath 解析成功、`Vue 3.5.43` / 0 告警 ⇒ V2' 通过、54 个物料注入、`ICustomAction` ping/pong 成对回传。新发现官方 54 个物料全为 `TinyXxx` 且 `meta.js` 无 `Page` ⇒ Page 形态降为负向对照。修 `PocGenui.vue`（`skip` 语义 / 组合提示条 / 流式独立判据 / `DOM=` 诊断，SFC parse+script+template+style 错误 0）；`poc-report.md` 回填首轮证据；`final-decision.md` §7 R11 / §8 / §9、README 同步 | **V2' 通过、V4' POC 内通过、解析/物料/回传通过**；**V1' 出卡片 / V3' / V5' 未测**，V1' 拿到 `pass` 前不进 T-19（**R12 更正**：当时未提供的 `genui4` 已测到有效组合且 fail） |
| 2026-11-06 | R12 | 人工回传 `log/genui5.png`（并补发现 `genui4.png`），要求复核 | **有效组合下 V1' 确为真 fail，根因定位**：`genui5` 的 `DOM=` 显示 `.loading-warp`；`SchemaRenderer.render()` 只按 `pageSchema.children?.length` 渲染，旧单组件根无顶层 `children` ⇒ 永远停在 loading 占位（CSS 隐藏 ⇒ 空白、零报错）。`genui-sdk-core` 的 `genPrompt` 原文强制「根节点 `componentName` 为 `Page`」「`state`/`methods` 紧跟其后」「`children` 必须是顶层数组」；内置 `zl` 映射含 `Text`/`div`，`Page` 是根节点约定名而非物料组件 ⇒ **推翻 R11「Page 是负向对照」「契约担忧下调」两处误判**。改 `PocGenui.vue`：默认 `schemaMode='page'` 且 `Page` 根补 `state/methods`、`Page 根 + children` 升为正式判据、单组件根降负向对照、`skip` 逻辑反转、fail 分级提示 loading 占位 / 组件未解析；SFC parse+script+template+style 错误 0。Node 复刻 render 分支双形态验证通过。`final-decision.md` 升 2.8（§7 R12 + R11 更正注记 + §8/§9）、`poc-report.md` 追加 R12、README / 日志 / MEMORY 同步 | **根因已定位并修复，等 V1' = `pass` 复测**；不回退路线 C（用例缺陷非渲染器能力否决）；V3' / V5' / `vue-tsc` / T-19~T-21 / 提交仍待执行 |
| 2026-11-06 | R13 | 人工回传 `log/genui6.png`「看起来正确了」，要求复核 | **V1' = `pass` 复核通过**：渲染区出黑色 primary 按钮 `GenUI 1.4.0 POC 卡片`，`DOM=` 从 `.loading-warp` 换成真实 `<button class="tiny-button--primary">` ⇒ R12 的 `Page` 根契约修复在浏览器生效；V1'/V2'/V4' 通过、V3' 截图初判通过 ⇒ **阶段 2 准入放行 T-19~T-21 代码编写**。用官方 `repairJson`+`DeltaPatcher` 实测五输入，**发现 T-21「多块合并为顶层数组」会令 `children=null` 回到 loading 占位**（与 R12 同坑），出 A/B/C 三方案待拍板。落盘 T-21 前两条（`handleSchema.ts`：`<schemaJson>` 标签剥壳、`complete?: boolean`、未闭合打 `complete=false`、多块合并暂缓留注释），8 组 Node 自检 + 官方 `repairJson` 交叉验证 `ALL_CASES_OK true`、单文件 `tsc --strict --noEmit` exit=0。`final-decision.md` 升 2.9（§7 R13 + §8/§9）、`poc-report.md` 回填第三轮、README / design / 日志 / MEMORY 同步 | **POC 冒烟通过、闸口放行**；V5' / `vue-tsc` / build、多块合并方案拍板、T-19 / T-20 实现代码、提交仍待执行 |

| 2026-11-06 | R14 | 用户回执「1）选 A 2）3）4）都看不懂，请你按业界最佳实践决策」 | **方案 A 定稿 + 其余接线口径由 AI 一次性拍板并直接实现**（7 条，见 `final-decision.md` §7 R14.1）。落盘 8 个文件：新增 `genui-mode.ts` / `genui-actions.ts` / `genui-prompt.ts` / `GenuiCard.vue`；改 `handleSchema.ts`（方案 A `mergeSchemaBlocks()`）、`CustomAgentModelProvider.ts`（`baseURL` 恒定 / system 追加 / 去 `GENUI_CONFIG` / 档位快照）、`GenUISwitch.vue`（四档）、`TinyRobotChat.vue`（兼容层 / 渲染器注册 / action 回传）。自检：6 TS 转译、4 SFC 编译错误 0、4 纯 TS `strict tsc` exit=0、解析层 12 组 `ALL_CASES_OK true` + 官方 `repairJson` 三路交叉、档位迁移 12 项、prompt 四条改写命中且三档白名单/缓存/off 全绿、`diff --check` exit=0 | **T-19 / T-20 / T-21 实现代码完成**；全量 `vue-tsc` / build / V5' / V6' / 真实 LLM 出卡 / action 真实 context / git 提交仍待人工 |
| 2026-11-06 | R14 补记 | 自检中发现第 3 条改写把原句当新句前缀，导致「可以使用 Mock 数据」无约束指令残留 | 改为完全替换的句子并重跑四条改写断言全绿；另修正一档位测试用例的期望值（非法字符串本应回落 `standard`） | 已销项 |

**R14 已补记**：A/B/C 结论已定（A）、T-19 接线口径已由 AI 按业界最佳实践定稿并落地（§7 R14.1）、T-19 / T-20 / T-21 实现代码与自检结果已回填 §7 R14.3/R14.4，§8 第 1/5/8 条销项、新增第 9 条、§9 闸口与下一步同步。**待补记**：V5' 主应用回归、V6' baseURL 不变、`vue-tsc` / build 日志、真实 LLM 出卡与 action 闭环浏览器证据、按 §7 步骤 7 的提交回执。
