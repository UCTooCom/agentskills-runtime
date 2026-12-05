# GenUI 在 web-admin 聊天中的实装集成 — 研究文档（research）

> SDD 六步流水线第 1 步（research）产物。
> 落点：`apps/agentskills-runtime/specs/genui-chat-integration/research.md`（铁律 1：runtime 自有 `specs/`，用户本轮亦点名此目录）
> 生成日期：2026-11-05 ｜ 版本：2.0 ｜ 状态：**已定稿（R4 / 2026-11-05）**；R4 实测见附录 D
> 关联工程：`web-admin`（`D:\UCT\projects\uctoo\apps\web-admin`）

## 本轮 SDD 执行方式（如实记录，便于闸口回放）

| 阶段 | 执行者 | 产物 |
|---|---|---|
| research 调研 | 两个只读 Explore 子 agent **真派生**（dsh-genui 架构 / web-admin 现状） | 本报告 §一~§五 |
| 硬事实复核 | 主 agent（读 `frameworks/vue/package.json`、`index.ts`、空 submodule、上游 `git show HEAD:`、vite alias、渲染扩展点） | 本报告 §四、§六 |
| spec | `sdd-spec-writer` 子 agent **真派生** | `spec.md` |
| design / tasks | 主 agent 依据已落盘前序产物撰写（主对话直跑路径，铁律 12：本步之内落盘） | `design.md` / `tasks.md` |

> 铁律 12 适用：四份文档均在各自步骤内用文件写入落盘，正文不只留在回复里。
> 铁律 16（git SOP）：本轮只产出文档、未编译未测试，**不触发提交闸口**；待用户在闸口 confirm 后按阶段提交。

---

# 用户原始需求

> 「这篇文章中的 dsh-genui 开源项目我已经 git clone 到了 `D:\UCT\products\gitcode\opentiny\dsh-genui`，我们 `D:\UCT\projects\uctoo\apps\web-admin` 项目虽然使用了 opentiny 技术栈，但是目前还没有真正将 genui 用起来，请参考 dsh-genui 制定一个将 genui 在 web-admin 项目中实装用起来的集成方案，之前好像是由于 opentiny 技术栈的各个 sdk 之间版本不匹配没能真正启用 genui，现在已经过了两个上游 opentiny 版本同步周期，试试能不能实际跑起来 genui。我期望的效果是，类似 sdh-genui，如果用户启用了 genui 的开关，那么用户和 agent 的聊天，agent 可以使用 genui 更生动形象的呈现结果。请使用 `...\skills\sdd` 目录中的规范驱动开发技能，先在 `...\agentskills-runtime\specs` 目录生成集成 genui 的工程文档。`specs` 和 `.codeartsdoer\specs` 目录中之前已有的集成 opentiny 和 webmcp 相关的工程文档也可以参考。」

- **目标**：在 web-admin 的「用户 ↔ Agent 聊天」里实装生成式 UI（GenUI）：用户打开开关后，Agent 回复可渲染为可交互的界面（图表 / 表单 / 卡片 / 工具），界面操作能回到对话继续推进。
- **范围（In Scope）**：GenUI 开关与状态、Agent 输出协议、消息内解析与渲染、交互回传、降级容错、版本/依赖闭环、双聊天入口一致性、POC 冒烟验证、本轮四份 SDD 工程文档。
- **非范围（Out of Scope）**：改造 `agentskills-runtime` 后端；把聊天组件替换成 `GenuiChat`；引入 React 技术栈；新建数据库表或列；降低 `@opentiny/tiny-robot` 0.5.1；覆盖式重写 `TinyRobotChat.vue`（该文件含多处本地修复）；本轮不做 code / test 步实现。
- **关键约束**：
  - 必须「**实际跑得起来**」，不能只出一份纸面方案；
  - 沿用「优先保留本地二次开发版本；如本地与上游实现相同功能则采纳上游方案」的一贯合并口径；
  - 输出目录由用户显式指定为 runtime 自有 `specs/`（铁律 1 冲突消解条款：用户指定优先）；
  - 使用 sdd 技能；参考既有 opentiny / webmcp 集成工程文档。

---

# 研究结果

## 一、现状与定位

### 1.1 与既有相关工程的关系（本工程是承接落地，不是从零起意）

| 既有工程 / 文档 | 结论 | 与本工程关系 |
|---|---|---|
| `.codeartsdoer/specs/opentiny_version_sync/spec.md` §0.6 **D5** | 「✅ **需集成最新版 genui-sdk 到 lib**」 | **直接上游决策**，本工程承接落地 |
| 同文档 §0.7 原则 3 | 「genui-sdk 需集成：研究并给出最新版 genui-sdk 集成到本地 lib 的方案（见 §5.8）」 | 同上 |
| 同文档 **§5.8.5「方案 A 可行性验证结论（2026-09-25 实测）」** | 「方案 A 可行，但必须采用 **renderer-only 切片**，不能整包 vendor `frameworks/vue`」；并给出 5 项验证与落地清单 | **本工程最重要的技术前提**，见 §四 |
| `.codeartsdoer/specs/webmcp-agent-web-operation/spec.md` §1.4 / §8.2 / **REQ-OP-08** | 「GenUI……本阶段只做可行性评估，输出结论文档，不落代码」「依赖 genui-sdk-vue，会引入整套低代码引擎栈，且当前依赖已被移除」 | 本工程正是把 REQ-OP-08 从「评估」推进到「实装」 |
| `specs/multimodal-native-chat/spec.md` L44 | 「**不**将 tiny-remoter 聊天组件重构或替换为 GenUI SDK 的 `GenuiChat`（仅对齐其多模态 wire 契约）」 | 本工程继承该边界：不换聊天组件，只挂渲染器 |
| `docs/tiny-robot-upgrade-0.5.1.md` | 0.5.1 移除 `STATUS` / `GeneratingStatus` / `BubbleMarkdownContentRenderer`，改用 `RequestState` / `ResponseProvider` / `BubbleRenderers.Markdown` | 版本冲突的原始证据 |
| 本轮前序 2 次上游同步（含 2026-11-05 增量同步） | genui-sdk `packages/` 仅 2 个元数据文件变更；`frameworks/vue` **未动** | 用户所说「过了两个同步周期」的实际影响，见 §四 |

**定位**：本工程 = 承接 D5 + REQ-OP-08 的**落地工程**，采用「在既有 `TinyRobotChat.vue` 的 `contentRendererMatches` 上挂渲染器」的增量改造，不替换聊天组件、不重构协议栈。

### 1.2 本质区别（决定不能简单复用）：clone 到的 dsh-genui 并不是文章所述项目

> **这是本轮最关键的前提纠正，直接影响方案选型。**

对 `D:\UCT\products\gitcode\opentiny\dsh-genui` 全仓检索（排除 `node_modules` / `.git`）：`@opentiny` 出现 **0 次**，`genui-sdk` / `@opentiny/genui-sdk-*` 出现 **0 次**。

| 维度 | 用户 clone 的仓库 | 文章《装上 OpenTiny dsh-genui 插件…》描述的项目 | 本项目 web-admin |
|---|---|---|---|
| 包名 | `@changfenhuang/dsh-genui@0.15.0` | 无 scope 的 `dsh-genui`（由其他维护者开发） | — |
| 底层 UI 栈 | **React 18** + 自研 38 类组件 | **Vue / OpenTiny GenUI SDK** | **Vue 3 + @opentiny/vue 3.32** |
| 协议 | 自研 ` ```dsh-ui ` JSON 围栏 + `dsh-ui` schema 白名单 | OpenTiny low-code schema（`{componentName:'Page',state,children}`） | 已存在 ` ```schemaJson ` 解析（未渲染） |
| 宿主 | DSH Cordis（`@deepseek-ai/dsh-*` ~50 个 peer 包） | DeepSeek Harness 插件 | uctoo `agentskills-runtime` + WebMCP |
| `@opentiny/*` 依赖 | **0** | 有 | 10 个（无 genui-sdk-*） |
| 开关 | 装/卸插件 + 2 个 profile 配置项；**无 UI toggle、无环境变量** | 文中「装上插件」 | 已有 `GenUISwitch.vue`（被门控隐藏） |

证据：`dsh-genui/README.zh-CN.md:112` 与 `README.md:112` 明确写道 npm 上另有一个**无 scope 的同名包 `dsh-genui`**，「由其他维护者基于 Vue/OpenTiny 开发」，与本插件「完全不兼容」，装了会被 DSH peer 依赖拒绝。

> **工程结论**：dsh-genui 只作**机制参照**（fence 协议、开关语义、prompt 教学、action 回传、JSON 自愈、本地优先交互、规模上限），**渲染层必须用 web-admin 自己的 Vue 栈 / OpenTiny GenUI SDK**。真正的 OpenTiny SDK 源码在同级 `D:\UCT\products\gitcode\opentiny\genui-sdk` 与本地快照 `apps/web-admin/src/lib/genui-sdk`。

### 1.3 与「近似系统」形似神异之处

| 形似点 | 神异点（决定做法不同） |
|---|---|
| dsh-genui 用 DOM `MutationObserver` 劫持宿主代码块渲染 GenUI | web-admin 有自己的 Vue 消息组件与 `contentRendererMatches` 扩展点，**应在渲染器注册处直接接管，不要照搬 DOM 劫持**（`dom-fence.tsx` 的 `.md-code-block` / `[data-chat-anchor-key]` 选择器全是 DSH 专有） |
| dsh-genui 用 `ctx.systemPrompt.section` 注入教学文本 | web-admin 的 `CustomAgentModelProvider` 用 `promptManager.getSystemPrompt()` + `providerOptions`，注入点不同 |
| dsh-genui 用 `IConversation.send()` 回传 action | web-admin 用 `useTinyRobotChat.ts:377 sendMessage()` / `TinyRobotChat.vue:483 handleSendMessage` |
| dsh-genui 的 `GenuiBlock` 是 React + CSS Modules | Vue 3 需 provide/inject 或 callback prop 等价物 |

## 二、已有可复用基础设施盘点（**这是本工程最大的资产**）

> web-admin 里 GenUI 并非「完全没有」，而是「**骨架齐备、渲染端缺失、开关被门控锁死**」。

| 类别 | 路径（相对 `apps/web-admin/`） | 能直接复用什么 | 复用方式 |
|---|---|---|---|
| 开关组件 | `src/lib/webmcp-sdk/packages/next-remoter/src/components/GenUISwitch.vue` | `defineModel<boolean>('genuiEnabled')`、按钮 UI | 原样复用，解除门控 + 加持久化 |
| 聊天核心 | `.../src/components/TinyRobotChat.vue` | `genUiAble`(L329)、`showGenUISwitch`(L341-348)、`isGenuiEnabled` 绑定(L472)、**`contentRendererMatches`(L622-703)**、`registerContentRenderer`(L719)、`CUSTOM_CONTENT_PRIORITY`(L620) | **源码级增量修改**（严禁覆盖，含 `linkifyTextNodes` bugfix 等本地修复） |
| 片段解析 | `.../src/composable/handleSchema.ts` | `ExtractedBlock = markdown \| schema-card \| html-artifact`、已识别 ` ```schemaJson `、`extractTextAndJson()` | 复用并扩展；`schema-card` 已有产出、只缺渲染器 |
| Prompt 教学 | `.../src/config/genui-config.ts` | `GENUI_CONFIG`（customComponents / customExamples / customActions，OpenTiny low-code schema 契约） | 改造复用（按开关条件注入，而非无条件合并） |
| 模型接入 | `.../src/composable/CustomAgentModelProvider.ts` | L160 开关切 baseURL、L439 `mergeProviderOptions(..., GENUI_CONFIG)`、L531 `extractTextAndJson(content.text)` | 改造复用 |
| 消息结构 | `.../src/composable/useMessageRoles.ts` | assistant / user 均 `customContentField: 'uiContent'` | 原样复用 |
| 发送通道 | `.../src/composable/useTinyRobotChat.ts` | L368 `send(...msgs)`、L377 `sendMessage(content)` | `REQ-GENUI-05` 回传直接复用 |
| 既有渲染器 | `.../src/components/HtmlArtifact.vue`、`BubbleImageRenderer.vue`、`ReviewCard.vue` | iframe artifact / 图片 / 评审卡 | **保持不动**（REQ-GENUI-12 回归基线） |
| Vite alias | `config/vite.config.base.ts` L67 / L72 / L76 | 三条 genui alias 已存在（空挂）；L80-83 的 0.5.1 兼容 shim | 复用并按切片重定向 |
| 0.5.1 兼容 | `.../src/shims/tiny-robot-kit-shim.ts` | polyfill `STATUS` / `GeneratingStatus` | 原样复用，不回退 |
| 后端字段 | `src/store/models/uctoo/aip_interaction_message.ts` | `artifact` / `data_items` / `final` / `chunk_index` / `last_chunk` | **复用，不新建表/列**（铁律 9） |
| SDK 快照 | `src/lib/genui-sdk/packages/{core,frameworks/vue,materials/vue-opentiny-vue}` | 官方 renderer 源码、core 工具、materials 组件 | 按 §5.8.5 做 **renderer-only 切片** |
| SSE 结构化片段 | `.../src/composable/eventStream.ts`、`App.vue` | `response.output_text.delta` / `tool-call-*` / `lrt_event`；`uiContent` 片段类型 | 复用现有片段通道 |

## 三、能力缺口分析（已有 vs 待建）

| 缺口 | 现状 | 待建（本工程范围） | 复用 / 新建 |
|---|---|---|---|
| G1 开关不可见 | `showGenUISwitch` 要求 `baseURL && genuiUrl`；web-admin 两入口都不传 `genuiUrl`（`App.vue:130-186`、`ChatRemoter.vue:103-163`），**恒 false** | 门控改为「本地渲染能力可用即显示」+ localStorage 持久化 | 复用 `GenUISwitch.vue` / 改造 `TinyRobotChat.vue` |
| G2 依赖解析失败 | `frameworks/vue/src/index.ts:8` import `@opentiny/tiny-schema-renderer`；`src/lib/genui-sdk/projects/tiny-schema-renderer/` **空目录**、`node_modules/@opentiny` 无此包 | npm 引入 `1.0.0-beta.6`（或等价版本）+ alias 指向切片而非整包 index | **新建**依赖声明 / 复用 alias 机制 |
| G3 渲染器缺失 | `schema-card` 被 `extractTextAndJson()` 解析出来，但 `contentRendererMatches` 的 4 条匹配里**没有** `schema-card` → 静默丢弃 | 注册一条 `schema-card` → 渲染器的匹配 | 复用 `registerContentRenderer` / **新建**渲染组件 |
| G4 协议教学不到位 | `GENUI_CONFIG` **无条件**合并进每次 `streamText` 的 `providerOptions`（L439），但渲染端不接；且 `genuiUrl` 指向 OpenTiny 托管服务 `agent.opentiny.design`，web-admin 未配置 | 按开关注入本地 system prompt 片段（fence 规范 + 组件白名单 + action 约定），**不依赖托管 genuiUrl** | 改造 `genui-config.ts` / 新建 `genui-system-prompt.ts` |
| G5 交互回传 | 无 | `[genui-action] <name> 组件数据: <JSON>` → `sendMessage()` → 下一轮 Agent | 复用发送通道 / **新建**回传协议与回调 |
| G6 JSON 容错 | 无（模型输出半截 JSON / CJK 标点 / 尾逗号直接失败） | 借鉴 dsh-genui 两级修复：`parsePartialGenuiSpec` + `repairFenceJson` 思路，坏节点丢弃后重解析 | **新建**轻量自愈模块（不引 React） |
| G7 降级 | 无 | 未启用 / 解析失败 / 渲染异常 → 保留 markdown 原文 + 诊断提示 | **新建**错误边界 |
| G8 双入口一致 | `src/views/chat/index.vue` → 本地 `ChatRemoter.vue`；`App.vue` → npm `TinyRemoter` 浮动助手，两条入口配置不同 | 开关状态与渲染能力统一 | 复用配置 / 改造两入口 |
| G9 安全边界 | 无 | 组件白名单、禁止任意 JS / HTML 执行、JSExpression 白名单解释或禁用、节点/深度/字符串上限 | **新建** |
| G10 可跑性判定 | 无实测 | **POC 冒烟**（T-01）：验证 renderer-only 切片在 Vite 6 / Vue 3.5 / tiny-robot 0.5.1 下能否编译并渲染一张卡片 | **新建**验证任务 |

## 四、版本兼容性核查结论 ——「过了两个同步周期，能不能实际跑起来」

### 4.1 本轮亲自实测的版本事实

| 项 | 本地 `src/lib/genui-sdk` | 上游 genui-sdk HEAD（`git show HEAD:`） | 判定 |
|---|---|---|---|
| `frameworks/vue/package.json` | `@opentiny/genui-sdk-vue@1.0.0` | **逐字一致**，`1.0.0` | 上游 **未升级** |
| `@opentiny/tiny-robot{,-kit,-svgs}` | `0.3.3` ×3（L78-80） | `0.3.3` ×3 | 上游 **未对齐** 0.5.1 |
| `@opentiny/vue*` | `~3.31.0` | `~3.31.0` | 与本地 `^3.32.0` 仍有落差 |
| `@opentiny/tiny-engine-builtin-component` | `^2.6.0` | `^2.6.0` | 低代码引擎栈依赖仍在 |
| `frameworks/vue/src/index.ts:8` | `import { RENDERER_SETTINGS_KEY } from '@opentiny/tiny-schema-renderer'` | **相同** | 整包 import 必炸 |
| `projects/tiny-schema-renderer/` | **空目录**（0 文件） | 上游为独立 workspace 项目 | vendored 快照未收编 |
| `node_modules/@opentiny/tiny-schema-renderer` | **不存在** | — | 无 npm 兜底 |
| web-admin 根 `package.json` | `tiny-robot-kit 0.5.1`（精确锁）、`@opentiny/vue ^3.32.0`、**0 个 genui-sdk-\* 依赖** | — | 冲突面仍在 |

补充：web-admin 既有 `vite.config.base.ts:64-66` 记录曾对 genui-sdk-vue 打过 `STATUS→RequestState`、`GeneratingStatus→processing`、`BubbleMarkdownContentRenderer→Markdown` 三类本地补丁；`:80-81` 与 `tiny-robot-kit-shim.ts:1-13` 是「版本不匹配」最直接的原始记载；`TinyRobotChat.vue:541` 明写「genui-sdk-vue 依赖已移除（上一发布版本无此依赖，且会引入整个 OpenTiny 低代码引擎栈）」。

### 4.2 判定：**根因没有因两次同步消解，但早已有绕开它的路径**

1. **「等上游升级」这条路走不通**：两个同步周期里 genui-sdk `packages/` 只改了 `materials/.../bundle.json` 与 `skill-generator/package.json` 两个元数据文件，`frameworks/vue` 一行未动；`1.4.0-*` 只是サイト/发布测试标签，未落到 framework 依赖。因此「同步满两轮就能跑」的假设**不成立**。
2. **但 §5.8.5 已实测证明冲突可绕开**（既有工程文档结论，本轮复核其前提仍成立）：
   - `frameworks/vue/src/renderer/GenuiRenderer.vue` 的 import 面为 `vue` + `@opentiny/tiny-schema-renderer` + `@opentiny/genui-sdk-core` + renderer/config-provider/chat 内部文件 —— **不含任何 `@opentiny/tiny-robot*`**；
   - tiny-robot 0.3.3 耦合全部集中在 `chat/` 子树（`GenuiChat.vue`、`CustomModelProvider.ts`、`tiny-robot-patch/*`），而**方案 A 不需要 `chat/`**；
   - 唯一间接耦合 `ConfigProvider.vue` 的 `ThemeProvider`，在 0.5.1 有导出 ✅；
   - 故采用 **renderer-only 切片**（`src/renderer/*` + `src/config-provider/*` + `src/chat/useChat.ts` + `src/chat/i18n/*`，排除 `chat/` 其余与 `legacy-*`）即可避开 0.3.3 vs 0.5.1。
3. **剩余硬阻塞收敛为 1 个**：`@opentiny/tiny-schema-renderer` 未安装（空 submodule + node_modules 无包）。该包已发布 `1.0.0-beta.6`，可走 npm 引入，不依赖上游同步。
4. **另有两个次要风险**：materials 包约 722K、依赖约 50 个 `@opentiny/vue-*@~3.31.0` 子包，与本地 `^3.32.0` 需实测；`GENUI_CONFIG` 的 low-code schema（含 `JSExpression`）与本地 Agent 实际输出能否对上需实测。

> **结论（回答用户「试试能不能实际跑起来」）**：
> **整包接入 `@opentiny/genui-sdk-vue` 仍然跑不起来**；但**「renderer-only 切片 + npm 引入 tiny-schema-renderer + 本地挂 `schema-card` 渲染器」这条路径有条件可跑**，且 0.5.1 / 0.3.3 冲突不再是拦路虎。
> 为保证「一定能跑起来」，本工程采用**双阶段**：阶段 1 用不依赖任何官方 SDK 包的 Vue 轻量渲染器打通全链路（开关 → 协议 → 渲染 → 回传），阶段 2 再把渲染组件替换为官方 `GenuiRenderer`（协议与 `find` 不变，切换成本极低）。POC 冒烟（T-01）是阶段 1/2 的准入判据。

## 五、推荐工程方案

### 5.1 总体形态

在 web-admin 既有 `TinyRobotChat.vue` 的 **`contentRendererMatches`** 上挂一条 `schema-card` 渲染器，配套「开关 → prompt 注入 → 围栏解析 → 渲染 → action 回传」五个增量模块；**不替换聊天组件、不引入 React、不动后端、不建表**。

### 5.2 核心编排草图

```
[用户] 打开 GenUI 开关 (GenUISwitch.vue, 持久化)
   │
   ▼
[TinyRobotChat.vue] genUiAble=true
   ├─→ [CustomAgentModelProvider] 按开关注入 GenUI 输出规范(system prompt)
   │        └─→ [Agent/LLM] 普通文本 + ```schemaJson 围栏
   └─→ [handleSchema.extractTextAndJson] → ExtractedBlock[]
            ├─ markdown      → 既有 markdown 渲染（不变）
            ├─ html-artifact → 既有 HtmlArtifact.vue（不变）
            ├─ review_required → 既有 ReviewCard.vue（不变）
            └─ schema-card   → 【新】GenuiBubbleRenderer.vue
                     ├─ 阶段1: 本地 Vue 轻量渲染器（@opentiny/vue 组件白名单）
                     └─ 阶段2: @opentiny/genui-sdk-vue GenuiRenderer (renderer-only 切片)
                              │
                              ▼ 用户点击/提交
                     [genui-action] <name> 组件数据: {json}
                              │
                              ▼
                     useTinyRobotChat.sendMessage() → 下一轮 Agent 输出新卡片
```

### 5.3 复用决策（严守「优先复用」）

- **默认复用**：`GenUISwitch.vue`、`TinyRobotChat.vue` 的 `contentRendererMatches` / `registerContentRenderer`、`handleSchema.ts`、`GENUI_CONFIG`、`useMessageRoles.uiContent`、`useTinyRobotChat.sendMessage`、三条 Vite genui alias、0.5.1 shim、`aip_interaction_message.artifact/data_items`、`eventStream.ts` 片段通道、既有 4 类渲染器。
- **不新建表/列（铁律 9）**：结构化片段走现有 `uiContent` 内存态 + 现有 `aip_interaction_message.artifact` / `data_items` JSON 字段即可承载，语义可直接复用，不存在「复用不成立」的情形。
- **必须新建的最小集合**：
  1. `genui-system-prompt.ts`（按开关注入的 fence 规范 / 组件白名单 / action 约定）
  2. `genui-fence.ts`（围栏规范化 + 两级 JSON 自愈 + 规模/白名单校验，纯 TS 无框架依赖）
  3. `GenuiBubbleRenderer.vue`（阶段 1 轻量渲染器；阶段 2 换成官方 GenuiRenderer 适配壳）
  4. `genui-action.ts`（`[genui-action]` 编解码 + 防抖 + 本地优先交互状态）
  5. `genui-enabled.ts`（开关持久化，localStorage，参考 next-wxt 的 `GENUI_ENABLED` key）
  6. `src/lib/genui-sdk-renderer/`（阶段 2 的 renderer-only 切片，若 POC 通过）
- **采纳上游的判据**：dsh-genui 的「fence 协议 / action 回传 / prompt 教学 / JSON 自愈 / 规模上限 / 本地优先交互」为**机制采纳**；OpenTiny GenUI SDK 的 `GenuiRenderer` 为**实现采纳**（同功能采纳上游方案）；本地二次开发的 `TinyRobotChat.vue` / `HtmlArtifact.vue` / shim **一律保留**。

### 5.4 需人工确认/实测的三个未知点（诚实标注，不臆测）

| 未知 | 影响 | 验证方式 |
|---|---|---|
| `@opentiny/tiny-schema-renderer@1.0.0-beta.6` 与 Vite 6 / Vue 3.5 的兼容性、其 `RENDERER_SETTINGS_KEY` / `SchemaRenderer` 契约是否与 renderer 切片一致 | 决定阶段 2 能否用官方渲染器 | T-01 POC |
| materials 包 722K + ~50 个 `@opentiny/vue-*@~3.31.0` 与本地 `^3.32.0` 的兼容 | 决定是否需要裁剪 materials 子集 | T-01 / T-11 |
| web-admin 主聊天链路的 `baseURL` 实际指向（`getRuntimeMcpUrl()` / `getRuntimeBackendUrl()`）与 `CustomAgentModelProvider` 的 `streamText` 是否经过后端 Agent | 决定 prompt 注入点放在前端 `system` 还是后端 | T-04 前先做只读确认，禁止凭印象改 |

## 六、关键设计决策与风险

1. **决策：不整包 vendor `frameworks/vue`**，采用 §5.8.5 renderer-only 切片。原因：整包 `index.ts` 依赖空 submodule 且拉入 `chat/` 的 0.3.3 耦合。
2. **决策：双阶段（先自研轻量渲染器打通链路，再换官方 GenuiRenderer）**。原因：用户明确要求「实际跑起来」，不能把成败押在未验证的 npm 包上；两阶段共用同一协议与 `find`，阶段 1 产出不浪费。
3. **决策：协议沿用 ` ```schemaJson ` + OpenTiny low-code schema**，不引 dsh-genui 的 `dsh-ui` 围栏。原因：`handleSchema.ts` 与 `GENUI_CONFIG` 已按该契约写好，且阶段 2 的 `GenuiRenderer` 原生消费该 schema；换协议会造成双重返工。dsh-genui 只借鉴机制。
4. **决策：开关门控从 `genuiUrl` 改为「本地渲染能力可用」**。原因：`genuiUrl` 指向 OpenTiny 托管 prompt 服务，web-admin 未配置也不应依赖外部托管服务。
5. **风险：JSExpression 可执行表达式**。OpenTiny low-code schema 的 `{type:'JSExpression', value:'this.state.x'}` 若被直接 eval 会形成注入面。缓解：阶段 1 禁用 JSExpression（降级为静态值），阶段 2 只走官方 renderer 的受控白名单，不自行 eval（REQ-GENUI-09）。
6. **风险：`TinyRobotChat.vue` 覆盖回退本地修复**。缓解：所有改动必须源码级增量，禁止整文件替换（§5.8.4 配套改动已明确该红线）。
7. **约束（工程红线）**：本轮只产出文档；AI 不运行 `cjpm build`，前端 `pnpm --filter ./apps/web-admin build` / `pnpm exec vue-tsc --noEmit` / 浏览器实测由人工在独立环境执行并回传结果；本轮不做 `code` / `test` 步。
8. **风险：双入口配置漂移**（路由聊天页 vs 全局浮动助手）。缓解：开关状态抽到单一模块 + 两入口同轮改造（REQ-GENUI-08）。

## 七、后续步骤指引（交接给 spec / design / tasks）

- **spec**：固化 REQ-GENUI-01~12（开关 / 协议 / 解析 / 渲染 / 回传 / 降级 / 版本 / 双入口 / 安全 / POC / 可观测 / 回归），DFX 量化到「schema ≤ 200 节点、深度 ≤ 8、单串 ≤ 2000 字符、首渲染 ≤ 300ms」，明确不建表不换组件。
- **design**：细化三条路线选型、版本对齐矩阵、renderer-only 切片清单、`contentRendererMatches` 接线契约、`[genui-action]` 回传协议、阶段 1→2 切换点、POC 判定表。
- **tasks**：约 16 条任务，T-01 必须是 POC 冒烟；按「协议与开关 → 解析与渲染 → 回传与降级 → 阶段 2 官方切片 → 回归验收」拓扑排序；附需求覆盖矩阵与人工验收清单。

---

# 附录 A：本研究直接复用的关键文件索引

| 用途 | 文件（相对路径） | 备注 |
|---|---|---|
| 官方 renderer 切片依据 | `.codeartsdoer/specs/opentiny_version_sync/spec.md` §5.8.5 | 直接采信其 5 项实测结论 |
| 上游决策 | 同文档 §0.6 D5 / §0.7 原则 3 | 本工程立项目的 |
| 阶段边界 | `.codeartsdoer/specs/webmcp-agent-web-operation/spec.md` REQ-OP-08、§8.2 | 从评估推进到实装 |
| 组件边界 | `specs/multimodal-native-chat/spec.md` L44 | 不换 GenuiChat |
| 版本迁移事实 | `apps/web-admin/docs/tiny-robot-upgrade-0.5.1.md` | 0.5.1 API 破坏清单 |
| 开关骨架 | `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/components/GenUISwitch.vue` | 原样复用 |
| 接线点 | 同目录 `TinyRobotChat.vue` L329/341-348/472/622-703/719 | 源码级增量 |
| 片段解析 | 同目录 `composable/handleSchema.ts` | 复用并扩展 |
| 协议教学 | 同目录 `config/genui-config.ts` | 改造复用 |
| 构建配置 | `apps/web-admin/config/vite.config.base.ts` L64-96 / L127-140 | alias 与扫描排除 |
| 官方 SDK 快照 | `apps/web-admin/src/lib/genui-sdk/packages/frameworks/vue/`、`core/`、`materials/vue-opentiny-vue/` | 阶段 2 切片来源 |
| dsh-genui 机制参照 | `D:\UCT\products\gitcode\opentiny\dsh-genui\src\shared\*`、`src\client\genui-runtime\schema.ts`、`src\plugin\index.ts`、`src\client\i18n\zh.ts` | **仅借鉴机制**，组件层不可复用（React） |
| 真正 OpenTiny SDK 仓 | `D:\UCT\products\gitcode\opentiny\genui-sdk` | HEAD 已核对 |

---

# 附录 B：本轮实测命令与结果摘要（可回放）

| 核查 | 结果 |
|---|---|
| `cat src/lib/genui-sdk/packages/frameworks/vue/package.json` | `1.0.0`；tiny-robot ×3 均 `0.3.3`；`@opentiny/vue ~3.31.0`；`@opentiny/tiny-engine-builtin-component ^2.6.0` |
| `git show HEAD:packages/frameworks/vue/package.json`（上游 genui-sdk） | 与本地**逐字一致** |
| `git show HEAD:packages/frameworks/vue/src/index.ts` | 第 8 行仍 import `@opentiny/tiny-schema-renderer` |
| `ls src/lib/genui-sdk/projects/tiny-schema-renderer/` | **空目录**（0 文件） |
| `ls node_modules/@opentiny/ \| grep schema` | 无输出（包不存在） |
| `grep -rl genui specs/ .codeartsdoer/specs/` | 命中 9 份既有阶段文档（见 §1.1） |
| `dsh-genui` 全仓 `@opentiny` 检索 | **0 处**（仅对 R1 误拿的 `@changfenhuang/dsh-genui@0.15.0` 成立；R3 重新 clone 后为 4 个，见附录 C） |

---

# 附录 C：R3 补充研究勘误（2026-11-05，主 agent 亲跑）

> **执行方式**：用户要求「用主 agent 再补充研究一下」，本轮由主 agent 直接读源码 / 跑命令 / 查 registry，**未派生任何子 agent**。
> **完整专报**：同目录 `research-dsh-genui-official.md`（含逐项文件路径 + 行号 + 原文引用 + 影响矩阵 + 待验证点）。
> **性质**：勘误与建议层，**保留上文 R1/R2 原文不删改**，便于闸口回溯。

## C.1 前提勘误

用户已从 <https://github.com/lhuans/dsh-genui> 重新 clone 到 `D:\UCT\products\gitcode\opentiny\dsh-genui`，覆盖了 R1 误拿的同名项目。实测：

- `git remote -v` → `github.com/lhuans/dsh-genui.git`；HEAD `e97733f`；`package.json:2-3` → `dsh-genui@0.3.1`（**无 scope**）。
- `package.json:88-91` → `@opentiny/genui-sdk-core@1.4.0`、`@opentiny/genui-sdk-materials-vue-opentiny-vue@1.4.0`、`@opentiny/genui-sdk-vue@1.4.0`、`@opentiny/tiny-schema-renderer@1.0.0-beta.6`。
- `README.zh-CN.md:216-220` → `schemaJson` 围栏 + OpenTiny GenUI SDK + 组件白名单 + 禁止 HTML/脚本；渲染栈为 Vue 3.5（宿主侧 React 18）。

**结论**：§1.2「本质区别（不能简单复用）」、§1.3、附录 A 里「dsh-genui 只作机制参照 / 组件层不可复用（React）」的判断**已失效**。当前项目正是文章所述案例，与 web-admin 同为 Vue + OpenTiny GenUI SDK + ` ```schemaJson ` 协议。不可搬的只剩 DSH Cordis 宿主层（§C.4）。

## C.2 版本结论修订（对应 §四）

R1 用「上游 git 源码树 `packages/frameworks/vue/package.json` 仍是 1.0.0、与本地快照逐字一致」推出「两个同步周期没让 GenUI SDK 升级」。**这个推理不成立**：源码树 `version` 滞后于 npm 发布线。

三方互证：

| 来源 | genui-sdk-vue | tiny-robot×3 | `@opentiny/vue` | tiny-schema-renderer |
|---|---|---|---|---|
| 本地 / 上游 git 源码树 | `1.0.0` | `0.3.3`×3 | `~3.31.0` | `workspace:*`（本地 `projects/` 空目录） |
| **npm registry 正式版** | **`1.4.0`** | `0.3.3`×3 | `~3.31.0` | **`1.0.0-beta.6`（devDep）** |
| `dsh-genui` devDeps + `pnpm-lock.yaml:4381-4397` | `1.4.0` | `0.3.3`×3 | `3.31.0` | `1.0.0-beta.6` |
| web-admin 根 | 无依赖 | `tiny-robot-kit 0.5.1` | `^3.32.0` | 无 |

`log/opentiny-update.md:28-39` 的 `@opentiny/genui-sdk-*@1.4.0-feature-github-action-test.{1,4}` tag 是同一条发布线的证据，R1 当时略过了。

**修订后的判定**：

1. **版本冲突根因仍未消解** —— 1.4.0 依旧钉死 0.3.3 / 3.31.0，「等同步到版本匹配」仍等不到。§4.2 的这一半结论**成立**。
2. **「SDK 不可用 / 只能依赖本地快照」不成立** —— 官方 1.4.0 三包 + `tiny-schema-renderer` 已在 npm 闭环，`dsh-genui@0.3.1` 已发布并有 12 个 vitest 用例与三张实机截图。**这是「GenUI 能跑起来」的实证，不再只是理论推断。**
3. **§4.2 第 3 条「剩余硬阻塞收敛为 1 个」需放宽** —— `tiny-schema-renderer` 在 npm 1.4.0 中是 **devDependency**，很可能已内联进 `dist/`，运行时是否需独立安装**未验证**，改为 T-01 POC 判据而非既定阻塞。
4. **§4.2 第 4 条 materials 体积** 有了权威值：`genui-sdk-materials-vue-opentiny-vue@1.4.0` 的 `unpackedSize = 283593`（约 277 KiB，14 文件）；`genui-sdk-core@1.4.0` = `175906`；`genui-sdk-vue@1.4.0` = `18132881`（42 文件）。R1 的「约 722K」估值为旧口径。
5. **core / materials 均不依赖 tiny-robot**；钉死 0.3.3 的只有 `genui-sdk-vue`，且耦合集中在 `chat/` 子树。故冲突落在「依赖树」而非必然落在「运行时模块图」。

## C.3 新学到的可移植机制（摘要，详见专报 §4）

| 机制 | 证据 | 对本工程的用处 |
|---|---|---|
| 官方 subpath import + `GenuiRenderer` props | `src/client/genui-card-element.ts:9-17,55-66`；registry exports 含 `./renderer` / `./config-provider` / materials `./meta` / `./materials` | **阶段 2 可不再手工 vendor 源码切片**；§5.8.5 方向正确但手段可简化；`design.md:296` 铁律 8「props 未实测」可销项 |
| 双格式协议 + 流式未闭合 + 单轮多块合并数组 | `src/client/split-assistant-text.ts:31-36,75-97,101-117`；`GenuiTextBody.tsx:48-57` | 补强 `handleSchema.ts`；对应 REQ-GENUI-03/04/06 |
| `ICustomAction` + `genPrompt(customActions)` 闭环 | `GenuiAssistantNodeView.tsx:59-80`；`src/index.ts:91-109` | 可替换 `[genui-action]` 自造文本协议；`context.state` 自动带回表单数据 |
| `genPrompt('Vue', meta, cfg)` + 三档 meta 白名单 | `src/index.ts:8-13,116-138`；`tests/authoring-prompt.spec.ts:36-38` | 官方组件白名单即可满足 REQ-GENUI-09；替代手写 `GENUI_CONFIG` |
| `adjustAuthoringPrompt` 四条改写 | `src/authoring-prompt.ts:30-44`；测试 L16-38 | **必避坑**：官方 genPrompt 把「只输出 schemaJson / 总是生成卡片」设为最高优先级，不改写会劫持普通问答 |
| 开关只控 prompt 注入、渲染常驻 | `prompt-mode.ts:2-10`；`prompt-mode-copy.ts:27`「已有卡片仍会渲染」 | 修正布尔开关语义歧义；四档 `off/mini/standard/plus` 为增强项 |
| 懒加载 / 降级 / 主题 / 样式桥 | `load-genui-runtime.ts:14-49`、`genui-card-element.ts:40-53`、`genui-theme.ts:50-68`、`genui-card-host.css` | 补强 REQ-GENUI-06/11；light DOM（`shadowRoot:false`）值得注意 |
| 测试门禁 | `tests/client-bundle-split.spec.ts` | thin client 不含 `vue` / `@opentiny` 值导入，可作隔离回归判据 |

## C.4 仍不可照搬的部分

`@deepseek-ai/cordis` 服务与 `ctx.slots` / `ctx.effect`、`dsh.client.inject` / `cordis.patch.yml`、React `GenuiAssistantNodeView` 的 Chat Node shadowing、`window.__ModuleLoader__` 模块表与 tsdown 构建流水线、DSH settings / systemPrompt 服务、`/dsh-genui/runtime.js` 与 `/api/dsh-genui/prompt` 路由。它们服务于「React 宿主里塞 Vue 插件」这一特定约束，web-admin 是 Vite + Vue，不需要整套照搬。

## C.5 顺带发现的两个 web-admin 风险

1. `config/vite.config.base.ts:67-68` 的字符串 `find: '@opentiny/genui-sdk-vue'` 按前缀命中，官方 subpath `@opentiny/genui-sdk-vue/renderer` 会被拼成 `.../src/index.ts/renderer` 而解析失败。采纳 subpath 前必须改成精确正则根入口 + 显式子路径 alias（或按 importer 分流）。L135-138 注释已确认三条 genui alias 目前**空挂**。
2. `src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts` 用硬编码绝对路径 `D:/UCT/projects/uctoo/apps/web-admin/node_modules/...` 绕过 alias 递归，换机器即失效、私有路径不宜进开源快照；但它也说明**本地已有一次 genui↔0.5.1 适配资产**（`STATUS` / `GeneratingStatus` polyfill）。

## C.6 对 §五推荐方案与 §六决策的影响

- §5.1 双阶段形态**保持不变**（阶段 1 零依赖确定可跑，仍是最稳的落地路径）。
- §六决策 1「不整包 vendor、采用 renderer-only 切片」的**方向保持**，但「切片」的实现手段建议升级为**官方 npm 1.4.0 subpath import**（路线 C，见专报 §7 / `design.md` §12），需要用户拍板 D1~D4。
- §六决策 3「协议沿用 ` ```schemaJson `、不引 `dsh-ui` 围栏」**仍然成立**（当前项目用的也是 `schemaJson`），但建议补 `<schemaJson>` 标签兼容、流式未闭合与多块合并。
- §六决策里的 `[genui-action]` 建议替换为官方 `ICustomAction`。
- §三 G2 / G4 / G5 / G10 的「新建」项需按上述重新评估；G1/G3（渲接端缺失、开关被门控锁死）不变。

## C.7 诚实标注（本轮未验证）

未在 web-admin 安装依赖、未跑前端 build、未做浏览器实测（用户全局约定由人工在独立 cmd 执行）。未验证：① `tiny-schema-renderer` 运行时是否需独立安装；② `@opentiny/vue 3.31` 与 `^3.32` 同图并存的样式冲突；③ 官方 `genPrompt` schema 与本地 `GENUI_CONFIG` / `handleSchema.ts` low-code 契约是否一致；④ 自定义元素 + light DOM 隔离在纯 Vue 宿主是否必要（Vite resolve 分流可能已足够）；⑤ `lib/genui-runtime.js` 产物体积（checkout 未执行 build）。

---

# 附录 D：R4 定稿前的补充实测（2026-11-05，主 agent 亲跑）

> 性质：**事实记录**（已落盘、已验证）。用户 R4 指令要求「版本标识同步」「硬编码优化」并拍板 D4；本附录记录支撑这三项的实测数据。结论与执行手册见 `final-decision.md`。

## D.1 版本标识三方实测

| 比对对象 | 方法 | 结果 |
|---|---|---|
| 本地 `src/lib/genui-sdk` vs **上游 git HEAD** | 逐包读 `package.json` 的 `name` / `version` | **12 个子包逐字一致**（`1.0.0` / `0.0.1` / `0.0.0`）→ 相对源码树**无滞后** |
| 本地 vs **npm 发布线** | `curl https://registry.npmjs.org/@opentiny%2f<pkg>/latest` 逐包取 `version`；三包另用 packument `/1.4.0` 核 `exports` / 依赖 | **10 个包 latest = 1.4.0**，本地仍写旧值 → **存在滞后** |
| 无发布线的包 | 同上 | `@opentiny/genui-sdk-benchmarks`、`@opentiny/genui-sdk-chat-completions` 返回 404 → 无上游版本可对齐，保持 `0.0.1` |
| webmcp-sdk / tiny-robot | 本地 9 + 7 个子包逐一比对上游 git HEAD | **版本全部一致，无滞后**，本轮不动 |

npm 1.4.0 的关键事实（packument 原文）：`genui-sdk-vue@1.4.0` 的 `exports` 含 `./renderer`、`./config-provider`、`./chat`、`./legacy-*` 等；依赖仍钉死 `@opentiny/tiny-robot{,-kit,-svgs} 0.3.3`、`@opentiny/vue ~3.31.0`，`@opentiny/tiny-schema-renderer@1.0.0-beta.6` 位于 **devDependencies**；`unpackedSize 18132881`（42 文件）。core `175906`、materials `283593`（14 文件）。core 与 materials **均不依赖 tiny-robot**。

**副作用核对**：全树对 genui-sdk 子包的依赖一律 `workspace:*`（`docs/`、`benchmarks/`、`frameworks/*`、`materials/*`、`server/`、`skill-generator/` 等），不引用具体版本号；Vite alias 指向源码文件路径、不读 `version`；`apps/web-admin/package-lock.json`（npm 残留）与根 `pnpm-lock.yaml`（权威）均无 genui-sdk 条目 → 改 `version` 不破坏依赖协议、不影响解析、不触发 lock 不一致；且 genui-sdk 快照未列入 `pnpm-workspace.yaml`。

**诚实标注**：标识同步 ≠ 内容升级。本地快照内容仍对应上游 git HEAD；D1 生效后运行时走 npm 正式包、快照不再进模块图。

## D.2 硬编码实测与分类

| 类别 | 实测位置 | 处置 |
|---|---|---|
| 运行态代码 | `src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts:16`：`export * from 'D:/UCT/projects/uctoo/apps/web-admin/node_modules/@opentiny/tiny-robot-kit/dist/index.mjs'` | 改为 7 层相对路径；`test -f` 通过，`realpath` → `.../@opentiny+tiny-robot-kit@0.5.1_.../dist/index.mjs`；相对路径不被 alias 的 bare specifier 前缀命中，仍绕过 alias 递归 |
| 构建配置注释 | `config/vite.config.base.ts:66` 含 `D:/UCT/products` | 去掉仓外私有路径 |
| 自动生成物 | `packages/next-wxt/.wxt/types/imports.d.ts` 共 14 处 `D:/UCT/...` | **不手改**：`git ls-files` 计数 **0**（未跟踪），被 `next-wxt/.gitignore:12` 的 `.wxt` 规则忽略；换机器在仓库根 `pnpm --filter @opentiny/next-wxt exec wxt prepare` 重建 |
| 历史文档 / 素材清单 | `README.md`、`README_en.md`、`SDK_TEST_REPORT.md`、`docs/*.md`、`skills/*/SKILL.md`、`src/views/website/assets/video/*.md` | 内容记录而非运行态代码，本轮不改（避免无关 diff 污染），登记为后续相对化事项 |

复核：`grep -rn -E '[A-Za-z]:[\\/]UCT' src/lib config scripts --include='*.ts' --include='*.tsx' --include='*.vue' --include='*.js' --exclude='imports.d.ts'` → **运行态残留 0 处**。

## D.3 D4 选型的业界依据（Vite 官方文档核对）

`vite.dev/config/shared-options` 原文要点：

- `resolve.alias` 类型为 `Record<string, string> | Array<{ find: string | RegExp, replacement: string }>` → **`find` 支持正则**，精确匹配可避免字符串前缀误伤；
- 「The order of the entries is important, in that the first defined rules are applied first」→ 精确规则放前面即可让 subpath 落到包自身解析；
- 「When aliasing to file system paths, always use absolute paths. Relative alias values will be used as-is and will not be resolved into file system paths」→ `replacement` 必须是绝对路径，正确写法是 `resolve(__dirname, ...)` 计算，**不是**写死盘符（与 D.2 的硬编码清理同源）；
- `resolve.dedupe`：用于「force Vite to always resolve listed dependencies to the same copy」，处理 hoisting / linked packages 导致的重复副本 → 防止 Vue 双实例。

结合本项目实测：宿主 Vue 3.5 + Vite 6 单构建图，GenUI SDK 同为 Vue 3.5，差异只是依赖树中 0.3.3 与 0.5.1 两个版本 → npm 嵌套依赖 + 精确 alias + `resolve.dedupe` 即可，**无需** dsh-genui 为 React 宿主采用的自包含 runtime bundle + custom element。完整判据与升级通道见 `final-decision.md` §2。

## D.4 本轮未验证

未安装 3 个依赖、未跑 `pnpm --filter ./apps/web-admin build` / `pnpm exec vue-tsc --noEmit`、未开浏览器、未提交 git（按用户全局约定由人工在独立 cmd 执行，pnpm 版命令见 `final-decision.md` §7）。V1'~V6' 判据仍待 POC 回填。
