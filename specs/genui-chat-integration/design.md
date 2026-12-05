# GenUI 在 web-admin 聊天中的实装集成 — 技术设计（design）

## 文档信息
- **项目名称**：`genui-chat-integration`（web-admin GenUI 生成式 UI 实装）
- **版本**：1.0
- **创建日期**：2026-11-05
- **作者**：SDD design 步（依据 `research.md` / `spec.md`）
- **状态**：**已定稿（R4 / 2026-11-05）**；§13 为生效设计层，code 步待执行
- **上游产物**：`research.md`（已落盘）、`spec.md`（已落盘）
- **下游产物**：`tasks.md`

> 依据铁律 8：本文所有 API / 路径 / 版本均标注「已实测」或「待 POC 验证」。**标「待验证」的条目在 code 步开始前必须先读源码确认，禁止凭印象编码。**

---

## 1. 设计概述

### 1.1 设计目标

1. 让 web-admin 聊天在**用户打开 GenUI 开关后**，把 Agent 回复中的结构化片段渲染为可交互界面，并把界面操作回传会话形成闭环。
2. **必须实际跑得起来**：不把成败押在「上游 genui-sdk 何时升级」，采用双阶段方案，阶段 1 零外部新依赖即可打通全链路。
3. 优先保留本地二次开发（`TinyRobotChat.vue`、`HtmlArtifact.vue`、0.5.1 shim），同功能处采纳上游实现（OpenTiny `GenuiRenderer`、dsh-genui 协议机制）。
4. 不替换聊天组件、不引入 React、不改造后端、不新建数据库表/列。

### 1.2 设计原则

| 原则 | 落地口径 |
|---|---|
| 增量挂接，不换骨架 | 所有渲染能力通过 `contentRendererMatches` / `registerContentRenderer` 接入，不动 `TrBubbleList` / `useConversation` |
| 协议先行，渲染可换 | 冻结 ` ```schemaJson ` 围栏 + schema 契约；阶段 1→2 只替换渲染组件，`find` 与解析层不变 |
| 复用优先（铁律 9） | 结构化片段复用 `uiContent` 内存态与 `aip_interaction_message.artifact/data_items`，**不建表不建列** |
| 同功能采纳上游 | 官方 `GenuiRenderer`（renderer-only 切片）为阶段 2 目标实现；自研轻量渲染器仅作为链路兜底 |
| 降级无损 | 未启用 / 解析失败 / 渲染异常时保留 markdown 原文，用户绝不丢内容 |
| 安全默认拒绝 | 组件白名单、禁 eval / 禁任意 HTML、规模上限；`JSExpression` 阶段 1 禁用 |
| 可回放 | 每阶段落盘 + 闸口；编译/浏览器实测由人工执行回传 |

### 1.3 技术选型

| 组件 | 技术选型 | 说明 |
|---|---|---|
| 语言 / 框架 | TypeScript + Vue 3（SFC）+ Vite 6 | 与 web-admin 现有栈一致，**不引 React** |
| 消息渲染扩展点 | tiny-robot 0.5.1 `BubbleProvider.contentRendererMatches` | 已实测接法（§3.6.1） |
| 片段协议 | Markdown 围栏 ` ```schemaJson ` + OpenTiny low-code schema JSON | 复用 `handleSchema.ts` / `GENUI_CONFIG` 既有契约 |
| 阶段 1 渲染器 | 纯 Vue 3 + 已有 `@opentiny/vue@^3.32.0` 组件白名单 | 零新依赖，保证可跑 |
| 阶段 2 渲染器 | `@opentiny/genui-sdk-vue` 的 `GenuiRenderer`（renderer-only 切片） | 同功能采纳上游实现 |
| 阶段 2 依赖 | `@opentiny/tiny-schema-renderer`（npm，§5.8.5 记为 `1.0.0-beta.6`）+ `genui-sdk-core` + materials 子集 | 需 T-01 POC 确认版本契约 |
| 交互回传 | `[genui-action] <name> 组件数据: <json>` → `sendMessage()` | 借鉴 dsh-genui `i18n/zh.ts` 协议 |
| 持久化 | localStorage（开关）+ 既有 `aip_interaction_message`（片段） | 不新建表 |
| 后端 | **不改造**；`agentskills-runtime` 保持现有 MCP / SSE 协议 | 见 §1.1 约束 |

---

## 2. 系统架构

### 2.1 架构图（主干链路与阶段边界）

```
┌──────────────────────────── web-admin (Vue 3 + Vite) ────────────────────────────┐
│                                                                                  │
│  [入口 A] src/views/chat/index.vue ─→ ChatRemoter.vue(本地定制) ─┐               │
│  [入口 B] src/App.vue ─────────────→ TinyRemoter(npm 全局助手) ──┤               │
│                                                                   ▼               │
│                        TinyRobotChat.vue（本地二次开发，禁止覆盖）                  │
│                     ┌──────────────────────┬───────────────────────┐            │
│                     │ GenUISwitch.vue      │ contentRendererMatches │            │
│                     │ (解除门控 + 持久化)   │ (4 条既有 + 1 条新增)  │            │
│                     └──────────┬───────────┴──────────▲────────────┘            │
│                                │ genUiAble             │ schema-card            │
│                                ▼                       │                        │
│            CustomAgentModelProvider.ts          handleSchema.ts                  │
│            · 按开关注入 system prompt 片段       · extractTextAndJson()          │
│            · providerOptions(GENUI_CONFIG)      · 新增 genui-fence 自愈/校验     │
│                                │                       │                        │
│                                ▼                       ▼                        │
│                     ┌───────────────────────────────────────────┐             │
│                     │【新】GenuiBubbleRenderer.vue（适配壳）      │             │
│                     │  阶段1: GenuiLightRenderer.vue（本地 Vue）   │             │
│                     │  阶段2: GenuiRenderer（官方 renderer-only）  │◄── 可替换   │
│                     └────────────────────┬──────────────────────┘             │
│                                          │ 点击 / 表单提交                      │
│                                          ▼                                     │
│                     genui-action.ts → useTinyRobotChat.sendMessage()            │
│                                          │                                     │
└──────────────────────────────────────────┼─────────────────────────────────────┘
                                           ▼
                     [既有] Agent / LLM（streamText / MCP+SSE，后端不改造）
                                           │ 下一轮回复带新 ```schemaJson 围栏
                                           └──────────────► 回到消息渲染
```

**既有渲染器（保持不动）**：`html-artifact` → `HtmlArtifact.vue`（iframe 沙箱）、`image_url` → `BubbleImageRenderer.vue`、`review_required` → `ReviewCard.vue`、含 URL 的 `text` → `linkifyTextNodes`。

### 2.2 模块划分

| 层 | 模块 | 状态 | 落点（相对 `apps/web-admin/`） |
|---|---|---|---|
| 配置层 | 开关状态 + 持久化 | 新建 | `src/lib/webmcp-sdk/packages/next-remoter/src/config/genui-enabled.ts` |
| 配置层 | 协议教学文本 | 新建 | `.../src/config/genui-system-prompt.ts` |
| 配置层 | 既有 `GENUI_CONFIG` | 改造 | `.../src/config/genui-config.ts` |
| 协议层 | 围栏规范化 / JSON 自愈 / 校验 | 新建 | `.../src/composable/genui-fence.ts` |
| 协议层 | 片段解析 | 改造 | `.../src/composable/handleSchema.ts` |
| 协议层 | action 编解码 | 新建 | `.../src/composable/genui-action.ts` |
| 接入层 | 模型 provider 注入 | 改造 | `.../src/composable/CustomAgentModelProvider.ts` |
| 接入层 | 开关 UI 与接线 | 改造 | `.../src/components/TinyRobotChat.vue`、`GenUISwitch.vue` |
| 渲染层 | 气泡适配壳 | 新建 | `.../src/components/GenuiBubbleRenderer.vue` |
| 渲染层 | 阶段 1 轻量渲染器 | 新建 | `.../src/components/GenuiLightRenderer.vue` + `genui-nodes/` 组件子集 |
| 渲染层 | 阶段 2 官方切片 | 新建（POC 通过后） | `src/lib/genui-sdk-renderer/`（renderer-only 切片） |
| 构建层 | alias / tsconfig / optimizeDeps | 改造 | `config/vite.config.base.ts`、`tsconfig.json` |
| 双入口 | 配置注入 | 改造 | `src/views/chat/index.vue`、`src/lib/.../ChatRemoter.vue`、`src/App.vue` |

### 2.3 组件交互（顺序）

1. 用户切换开关 → `genui-enabled.ts` 写 localStorage → `genUiAble` 变化（既有 `watch(genUiAble, updateLLMConfigFromModel, {immediate:true})`，`TinyRobotChat.vue:538`）。
2. `CustomAgentModelProvider` 按 `isGenuiEnabled` 决定是否在 `system` 中拼接 GenUI 输出规范；`providerOptions` 改为**条件合并** `GENUI_CONFIG`（现状 L439 是无条件合并）。
3. Agent 流式回复 → `CustomAgentModelProvider.ts:531` 的 `extractTextAndJson(content.text)` 产出 `ExtractedBlock[]`（既有）。
4. `schema-card` 块写入 `uiContent`（`useMessageRoles.ts:146` 的 `customContentField`）。
5. `TrBubbleProvider` 按 `contentRendererMatches` 匹配；新增的 `schema-card` 匹配优先级与既有一致（`CUSTOM_CONTENT_PRIORITY = BubbleRendererMatchPriority.CONTENT - 1`）。
6. `GenuiBubbleRenderer.vue` 解析/校验 spec → 阶段 1 或阶段 2 渲染器 → 生成 Vue 组件树。
7. 用户交互 → `genui-action.ts` 编码 → `sendMessage()` → 下一轮。

---

## 3. 详细设计

### 3.1 路线选型（决策记录）

| 路线 | 做法 | 能否跑起来 | 版本冲突 | 成本 | 结论 |
|---|---|---|---|---|---|
| **A 官方整包接入** | 直接 `import '@opentiny/genui-sdk-vue'`，vendor 整个 `frameworks/vue` | ❌ | 高（0.3.3 vs 0.5.1 + 空 `tiny-schema-renderer` submodule） | 高（722K materials + 低代码引擎栈） | **否决** |
| **B renderer-only 切片 + 官方 GenuiRenderer** | 按 §5.8.5 只取 `renderer/*` + `config-provider/*` + `chat/useChat.ts` + `chat/i18n/*`，npm 装 `@opentiny/tiny-schema-renderer`，alias 指向切片入口 | ✅ 有条件 | **低**：renderer 子树零 `@opentiny/tiny-robot*` 导入；仅 `ThemeProvider` 间接耦合且 0.5.1 有导出 | 中 | **阶段 2 主推**（同功能采纳上游实现） |
| **C 纯 Vue 轻量渲染器 + dsh-genui 机制** | 不依赖任何 genui-sdk 包，用已有 `@opentiny/vue` 组件白名单渲染 ` ```schemaJson `，借鉴 dsh-genui 的 fence / action / 自愈 / 规模上限 | ✅ **确定可跑** | **零** | 低 | **阶段 1 MVP**，保证链路先通 |
| **D dsh-genui embed / standalone via iframe**（R3 勘误：包名是 R1 误拿的旧 clone，当前仓库为 `dsh-genui@0.3.1`；否决结论仍成立，理由见 §12.1 F1） | 引入 `@changfenhuang/dsh-genui` 的 React 18 `GenuiBlock` + 独立 runtime | ✅ 但 | 无（隔离） | 高（React 18 + 两套 UI 栈 + `window.__ModuleLoader__` 协议 + DSH peer 包） | **否决**（违反「不引 React」「同栈」约束） |
| **E 替换聊天组件为 GenuiChat** | 整段换掉 `TinyRobotChat.vue` | ❌ | 高 | 极高 | **否决**（`multimodal-native-chat/spec.md` L44 明确边界；且会回退本地多处修复） |

**决策：C → B 双阶段**。
- 阶段 1（C）先打通「开关 → 协议 → 解析 → 渲染 → 回传」全链路，**不引入任何新的 npm 依赖**，因此不受版本问题影响，可直接回答用户「能跑起来」。
- 阶段 2（B）在 T-01 POC 通过后，把 `GenuiBubbleRenderer.vue` 内部的渲染实现换成官方 `GenuiRenderer`；**协议层、`find` 匹配、action 回传、开关全部不动**，阶段 1 产出零浪费。
- 若 T-01 POC 判定 B 不可行，则**停在阶段 1 并记为已交付**（有明确回退位，不阻塞用户价值）。

### 3.2 版本兼容与依赖闭环（REQ-GENUI-07）

#### 3.2.1 版本对齐矩阵（本轮实测）

| 依赖 | 本地 web-admin | `genui-sdk-vue@1.0.0` 声明 | 处置 |
|---|---|---|---|
| `@opentiny/tiny-robot{,-kit,-svgs}` | **0.5.1**（精确锁，D1 不可让步） | `0.3.3` ×3 | renderer-only 切片**不含该导入**，冲突绕开；**不**降级、**不**改 0.5.1 shim |
| `@opentiny/vue` | `^3.32.0` | `~3.31.0` | 不做版本对齐；阶段 1 直接用 3.32；阶段 2 materials 子集需 T-01 实测 |
| `ai` | `^7.0.15`（根） / `^6.0.0`（next-remoter 声明） | — | 既有差异，本工程不触碰 |
| `@opentiny/tiny-schema-renderer` | **缺失**（`projects/` 空目录 + node_modules 无包） | `workspace:*`（devDep）+ `index.ts:8` 直接 import | 阶段 2 走 npm（§5.8.5 记 `1.0.0-beta.6`），**T-01 验证**；阶段 1 完全不需要 |
| `@opentiny/genui-sdk-core` | 快照 `0.0.1` 存在 | `workspace:*` | 阶段 2 vendor 进 `src/lib/genui-sdk-renderer/core`，`workspace:*` → 本地 alias |
| materials `vue-opentiny-vue` | 快照 `1.0.0` 存在 | `workspace:*` | 阶段 2 **裁剪子集**（只保留实际用到的组件），避免 722K + 50 个 `@opentiny/vue-*@~3.31.0` 全量引入 |
| `@opentiny/tiny-engine-builtin-component` | 无 | `^2.6.0` | **不引入**：属于 `chat/` 与低代码引擎栈，切片不需要（T-01 复核） |

#### 3.2.2 两个同步周期的实际影响（回答用户）

上游 genui-sdk HEAD 的 `frameworks/vue/package.json` 与本地快照**逐字一致**，`packages/` 两轮只改了 `bundle.json` 与 `skill-generator/package.json`。因此：

> **「等同步到版本匹配」等不到**——上游根本没改 framework 依赖。真正让 GenUI 能跑的不是同步，而是**换接入形态**：从「整包 import」改为「renderer-only 切片」+「本地轻量渲染器兜底」。本设计把这一判定固化为 T-01 POC 的准入条件。

#### 3.2.3 构建配置改造（已实测现有值）

`config/vite.config.base.ts`：
- L67 `find: '@opentiny/genui-sdk-vue'` → 阶段 2 改为指向 `src/lib/genui-sdk-renderer/index.ts`（**切片入口而非整包 `frameworks/vue/src/index.ts`**），以避开第 8 行的 `tiny-schema-renderer` 直接 import；
- L72 / L76 的 core / materials alias 保留，replacement 按需指向切片目录；
- L80-83 `tiny-robot-kit` shim **保持不动**；
- L112-118 `optimizeDeps.exclude` 阶段 2 需追加 `@opentiny/tiny-schema-renderer`（若实测需预构建则改为 include，T-01 决定）；
- L127-140 `optimizeDeps.entries` 固定 `index.html` 的规则**保持不动**（既有防扫描污染决策）；
- `tsconfig.json` 现只有 3 条 paths（无 genui 映射），阶段 2 需补 `@opentiny/genui-sdk-vue` / `-core` / materials / `tiny-schema-renderer` 的类型映射（**待 T-01 确认后添加**）。

### 3.3 开关与状态（REQ-GENUI-01 / 08）

**现状**：`TinyRobotChat.vue:341-348`

```ts
const showGenUISwitch = computed(() => {
  const config = llmConfigsRef?.value?.length ? selectedModel.value : (props.llmConfig as UnifiedModelConfig | undefined)
  if (!config) return false
  return !!(config.baseURL && config.genuiUrl)   // ← web-admin 两入口均未传 genuiUrl ⇒ 恒 false
})
```

**改造**：
1. 门控改为「渲染能力可用」：`showGenUISwitch = genuiRenderAvailable`（阶段 1 恒 true，因为零依赖；阶段 2 由 T-01 POC 结果决定）。**移除对 `genuiUrl` 的依赖**——`genuiUrl` 指向 OpenTiny 托管 prompt 服务（`https://agent.opentiny.design/api/v1/ai/prompt`），web-admin 未配置也不应依赖。
2. `CustomAgentModelProvider.ts:160` 的 `finallyBaseURL = isGenuiEnabled ? genuiUrl || baseURL : baseURL` **不再因开关切换 baseURL**（否则开关一开就把请求打到未配置的托管服务）；改为仅切换 prompt / 解析开关。此项为 **P0 行为变更**，须在 T-04 明确验证。
3. 新增 `genui-enabled.ts`：`load()` / `save(v)` / `watch`，localStorage key 复用 next-wxt 既有语义 `next-remoter-genui-enabled`（`packages/next-wxt/entrypoints/sidepanel/utils/storage-keys.ts:18`），保证浏览器扩展与 Web 端语义一致。
4. 双入口：`src/views/chat/index.vue` → `ChatRemoter.vue` → `TinyRobotChat.vue` 与 `src/App.vue` → npm `TinyRemoter` 两条链路都绑定同一个 `genui-enabled.ts`；两入口同轮改造（REQ-GENUI-08）。

### 3.4 Agent 输出协议与 prompt 注入（REQ-GENUI-02）

#### 3.4.1 冻结的片段协议

沿用 `handleSchema.ts:23-28` 既有标记，**不引入 dsh-genui 的 `dsh-ui` 标签**：

````
```schemaJson
{"componentName":"Page","state":{},"children":[{"componentName":"h3","props":{},"children":"本周概览"}]}
```
````

- 理由：`extractTextAndJson()` 已按该契约解析；`GENUI_CONFIG.customExamples`（`genui-config.ts:35-65`）已是该 schema；阶段 2 的 `GenuiRenderer` 原生消费该 schema。换协议会造成解析层与阶段 2 双重返工。
- 借鉴 dsh-genui 的**机制**（不照搬其标签）：围栏书写铁律、组件白名单教学、"默认就该出 UI" 触发规则、字段名速查、JSON 严格性、`[genui-action]` 回传约定、≥3 组件先验后发。

#### 3.4.2 注入点（已实测）

- `CustomAgentModelProvider.ts:430-439`：`streamText({ model, system: this.promptManager.getSystemPrompt(), ..., providerOptions: mergeProviderOptions(this.llmConfig.providerOptions, GENUI_CONFIG) })`。
- 改造：
  1. `GENUI_CONFIG` 由**无条件合并**改为 `isGenuiEnabled?.value ? mergeProviderOptions(...) : this.llmConfig.providerOptions`（避免未启用时仍向模型发 GenUI 参数）。
  2. 新增 `genui-system-prompt.ts` 导出 `GENUI_OUTPUT_SECTION`（中文，参照 dsh-genui `src/plugin/index.ts:92-132` 的 `GENUI_SECTION_TEXT` 结构，但换成本地 schema 契约）；在 `getSystemPrompt()` 之后按开关条件拼接。
  3. **待确认（诚实标注）**：web-admin 主聊天链路 `baseURL` 实际取自 `getRuntimeMcpUrl()` / `getRuntimeBackendUrl()`（`src/utils/runtime-config.ts`），`streamText` 是否经过后端 Agent、后端是否会重写 `system`，T-04 前必须只读确认，**禁止凭印象改注入位置**。若后端重写 system，则改为在 `providerOptions` 或消息前置片段中携带。

#### 3.4.3 交互回传协议（REQ-GENUI-05）

借鉴 dsh-genui `src/client/i18n/zh.ts` 的 `action.inline`：

```
[genui-action] <action>。用户刚刚在界面中触发了动作 "<action>"，请根据组件数据执行相应操作，并用 schemaJson 输出更新后的界面。 组件数据: <JSON>
```

- 编码：`genui-action.ts` 的 `encodeGenuiAction(action, payload)`；解码/识别：`isGenuiActionText()`（供测试与可观测）。
- 发送：复用 `useTinyRobotChat.ts:377 sendMessage(content)`（或 `TinyRobotChat.vue:483 handleSendMessage`），**不新开接口**。
- 本地优先交互：排序 / 过滤 / 单选判卷 / tabs 切换在组件内即时完成、零往返；仅携带 `action` 的提交类手势才回传；`slider` 类连续手势按 dsh-genui 的 300ms 尾沿防抖（`GENUI_ACTION_DEBOUNCE_MS`）。
- 状态：交互状态按「会话 + 内容指纹」存 localStorage（参考 dsh-genui `interaction-store.ts`），刷新可恢复、内容变化即重置。

### 3.5 解析层（REQ-GENUI-03 / 06）

`handleSchema.ts` 扩展点（保持 `ExtractedBlock` 联合类型不变，避免波及既有渲染器）：

| 能力 | 设计 | 借鉴来源 |
|---|---|---|
| 围栏标签容错 | `normalizeFenceLanguage()`：大小写、首尾空格、行尾 `>`/中文标点 | dsh-genui `src/shared/fence-language.ts:5-6` |
| 流式部分 JSON | 一次前向括号栈扫描，收集已闭合节点前缀，`JSON.parse` 最长优先 | `parse-partial.ts` 思路（**重写为纯 TS，不 import React 模块**） |
| 两级自愈 | tier-1：串内半角引号 / 尾逗号 / CJK 标点 / 无值键；tier-2（仅围栏闭合后）：补闭合符、截断到平衡根 | `src/shared/fence-repair.ts` |
| 坏节点丢弃 | 校验失败节点剔除后整体重解析一次 | `partialRepairGenuiSpec()` 思路 |
| 规模上限 | `maxNodes 200 / maxDepth 8 / maxString 2000 / maxTableRows 50`（与 dsh-genui `GENUI_LIMITS` 对齐） | `genui-runtime/limits.ts` |
| 组件白名单 | 显式 `Set<componentName>`，白名单外节点降级为文本 | `COMPONENT_SCHEMAS` 思路 |
| 未闭合围栏 | 取到文本末尾并标记 `partial`，渲染已闭合部分，不丢内容 | `handleSchema.ts:109-112` 既有行为 |

**降级链**：`解析失败 → 保留原始 ```schemaJson 代码块（markdown） + 一行诊断提示 → 不抛异常到气泡外层`。

### 3.6 渲染层（REQ-GENUI-04 / 12）

#### 3.6.1 接线契约（**已实测**，`TinyRobotChat.vue:619-729`）

```ts
const CUSTOM_CONTENT_PRIORITY = BubbleRendererMatchPriority.CONTENT - 1   // L620
const contentRendererMatches = ref<any[]>([ /* 4 条既有 */ ])              // L622-703
function registerContentRenderer(key: string, renderer: (content: any) => VNode) {
  const match: any = {
    find: (_message: any, content: any) => content?.type === key,          // L722
    renderer: markRaw(toContentComponent(renderer)),                        // L723
    priority: CUSTOM_CONTENT_PRIORITY,                                      // L724
    __key: key
  }
  contentRendererMatches.value = [...contentRendererMatches.value.filter((m: any) => m.__key !== key), match]
}
```

新增一条（放在既有 4 条之后 / 或调用 `registerContentRenderer('schema-card', ...)`）：

```ts
// 设计示意（code 步按此契约落实现，禁止改为官方旧式 :content-renderers prop）
{
  find: (_message, content) => content?.type === 'schema-card',
  renderer: markRaw(toContentComponent((content) =>
    h(GenuiBubbleRenderer, {
      raw: typeof content.content === 'string' ? content.content : JSON.stringify(content.content),
      enabled: genUiAble.value,
      onAction: (action, payload) => dispatchGenuiAction(action, payload)
    })
  )),
  priority: CUSTOM_CONTENT_PRIORITY,
  __key: 'schema-card'
}
```

> ⚠️ 历史坑（`TinyRobotChat.vue:543-546`）：0.5.1 的 `BubbleProvider` **只接受 `contentRendererMatches`**，曾误写 `:content-renderers`（不存在的 prop）导致图片渲染器与 `registerContentRenderer` 全部静默失效。禁止回退。

#### 3.6.2 阶段 1：`GenuiLightRenderer.vue`

- 纯 Vue 3 SFC，零新增 npm 依赖；只使用 web-admin 已有的 `@opentiny/vue@^3.32.0` 与原生元素。
- 组件子集（一期）：`Page`（容器）、`h3`/`Text`、`Card`、`Button`、`Input`、`Select`、`Radio`、`Checkbox`、`Table`（本地排序/过滤）、`Stat`/`Badge`、`Progress`、`Chart`（若需图表，复用已 `optimizeDeps.include` 的 `echarts`）。
- `JSExpression` **禁用**：阶段 1 遇到 `{type:'JSExpression', value:'...'}` 一律降级为静态文本或 `state` 初值，不做 eval（REQ-GENUI-09）。
- 交互：仅带 `action` 的控件可点击；无 `action` 的按钮渲染为 `disabled`（借鉴 dsh-genui「诚实交互」）。

#### 3.6.3 阶段 2：官方 `GenuiRenderer`（renderer-only 切片）

按 `opentiny_version_sync/spec.md` §5.8.5 落地清单：

1. vendor `packages/core` → `src/lib/genui-sdk-renderer/core`（`@opentiny/genui-sdk-core@0.0.1`，依赖均为普通 npm 包）；
2. vendor `frameworks/vue` 的**切片**：`src/renderer/*`（5 个文件）、`src/config-provider/*`、`src/chat/useChat.ts`、`src/chat/i18n/*`；**排除** `src/chat/` 其余部分与 `legacy-*`；
3. materials `vue-opentiny-vue` **裁剪子集**（只保留实际渲染用到的组件），避免 722K 全量；
4. `config/vite.config.base.ts` L67 的 `@opentiny/genui-sdk-vue` alias 指向切片自建 `index.ts`（**不**指向 `frameworks/vue/src/index.ts`，以绕开 L8 的 `tiny-schema-renderer` 直接 import 与 `chat/` 导出）；
5. npm 引入 `@opentiny/tiny-schema-renderer`（版本 **T-01 POC 确认**）；
6. `GenuiBubbleRenderer.vue` 内部把阶段 1 渲染器替换为官方 `GenuiRenderer` 适配壳，`find` / 解析 / action / 开关**全部不变**。

> **铁律 8 提醒**：`GenuiRenderer.vue` 的 props 名、`GENUI_CONFIG` / `GENUI_MATERIALS` injection token 用法、`SchemaRenderer` 入参形态，**本轮未逐行实测**；code 步开始前必须先读 `frameworks/vue/src/renderer/GenuiRenderer.vue` 与 `src/renderer/renderer.types`，确认后再写适配壳，禁止凭印象猜 API。

### 3.7 降级与容错（REQ-GENUI-06）

| 场景 | 系统行为 | 用户感知 |
|---|---|---|
| 开关关闭 | 不注入 prompt、不解析 `schema-card`（按 markdown 显示围栏原文） | 纯文本聊天，与现状一致 |
| JSON 不完整（流式中间态） | 渲染已闭合节点，标记 partial | 界面边生成边出现 |
| JSON 修复失败 | 保留原始代码块 + 诊断行 | 内容不丢，提示「生成式界面解析失败，已显示原文」 |
| 组件白名单外 / 超规模 | 越界节点降级为文本 / 截断并提示 | 不白屏 |
| 渲染组件抛异常 | Vue `onErrorCaptured` 错误边界兜底 → markdown 原文 | 不白屏、不中断会话 |
| 阶段 2 依赖缺失 | 构建期 alias 未命中 → **自动退回阶段 1**（`genuiRenderAvailable=false`） | 功能可用，控制台告警 |
| action 发送失败 | 保留输入态 + toast 重试 | 不丢用户填写内容 |

### 3.8 安全边界（REQ-GENUI-09）

1. **组件白名单**：`componentName` 必须在显式 Set 内；阶段 2 走官方 renderer 的受控 materials 白名单。
2. **禁止任意执行**：不 `eval`、不 `new Function`、不 `v-html` 渲染模型输出；`JSExpression` 阶段 1 禁用，阶段 2 只交由官方受控解释器。
3. **禁止任意 HTML**：完整 HTML 文档继续走既有 `HtmlArtifact.vue` 的 iframe 沙箱（`allow-scripts`、不给 `allow-same-origin`），本工程不改变其安全模型。
4. **规模上限**：节点 ≤200、深度 ≤8、单串 ≤2000 字符、表格行 ≤50；超限拒绝渲染并降级。
5. **禁止收集敏感信息**：prompt 教学文本明确禁止生成密码 / API Key / Token 输入框（借鉴 dsh-genui `SKILL.md` 秘密禁令）。
6. **回传内容**：`[genui-action]` 的 payload 只含界面交互数据，透传前做 JSON 序列化与长度上限。

### 3.9 可观测性（REQ-GENUI-11）

- 统一日志前缀 `[web-admin:genui]`：开关变更、围栏命中数、修复尝试次数、渲染器选择（light / official）、action 回传、降级原因。
- 计数（内存 / localStorage）：`fence_total` / `fence_repaired` / `render_failed` / `action_sent`。
- 不新增后端埋点接口，避免扩大改造面。

---

## 4. 数据设计

### 4.1 领域对象（逻辑约束，非表结构）

**`ExtractedBlock`**（既有，`handleSchema.ts:1-4`）：本工程**不新增类型分支**，仅让 `schema-card` 分支有渲染器接管。

**`GenuiSpec`（协议契约，冻结）**：
- `componentName`：必填，字符串，必须在组件白名单内；根建议 `Page`。
- `state`：可选，普通 JSON 对象，值禁止函数 / 表达式字符串（阶段 1）。
- `children`：节点数组或字符串；节点 ≤200、深度 ≤8。
- `props`：组件属性，禁止 `v-html` / 事件字符串 / URL `javascript:`。
- `action`（本地扩展）：可选字符串，标识该控件的回传动作名；无 `action` 的交互控件渲染为 disabled。

**`GenuiActionMessage`**：`{ prefix: '[genui-action]', action: string, payload: Record<string, unknown> }`，序列化为一条普通 user 消息。

### 4.2 持久化（复用，不新建表/列 —— 铁律 9）

| 数据 | 载体 | 理由 |
|---|---|---|
| 开关状态 | localStorage `next-remoter-genui-enabled` | 与 next-wxt 既有 key 语义一致，前端局部状态无需入库 |
| 交互状态 | localStorage（会话 + 内容指纹为 key） | 刷新恢复、换内容重置；不涉及业务数据 |
| 消息结构化片段 | 内存 `uiContent`（`useMessageRoles.ts:146`） | 既有字段，语义直接复用 |
| 后端持久化 | `aip_interaction_message.artifact` / `data_items` / `final` / `chunk_index` | 既有模型（`src/store/models/uctoo/aip_interaction_message.ts`）已有片段/分块/artifact 字段，**复用明显成立**，无需新建表列 |

> 铁律 9 结论：**本工程不新增任何表或列**，也不新增 `permissions` / `role_has_permission` 登记（无新增后端路由）。

### 4.3 数据关系

```
Agent 文本流 → ExtractedBlock[] → uiContent[] → 气泡渲染器匹配
                                    ├── schema-card → GenuiBubbleRenderer
                                    ├── html-artifact → HtmlArtifact (既有)
                                    ├── image_url / review_required / text → 既有
                                    └── markdown → 既有
GenuiActionMessage → sendMessage() → 新一条 Agent 文本流（闭环）
```

---

## 5. 接口设计

### 5.1 内部接口（新建模块对外的契约）

| 模块 | 导出 | 签名 / 形态 | 消费者 |
|---|---|---|---|
| `genui-enabled.ts` | `loadGenuiEnabled()` / `saveGenuiEnabled(v)` / `useGenuiEnabled()` | `boolean` / `Ref<boolean>` | 两入口、`TinyRobotChat.vue` |
| `genui-system-prompt.ts` | `GENUI_OUTPUT_SECTION` | `string` | `CustomAgentModelProvider` |
| `genui-fence.ts` | `normalizeFenceLanguage(raw)` / `resolveGenuiSpec(raw, {settled})` / `validateGenuiSpec(spec)` | 纯 TS，返回 `{ok, spec?, reason?}` | `handleSchema.ts`、`GenuiBubbleRenderer.vue` |
| `genui-action.ts` | `encodeGenuiAction(action, payload)` / `dispatchGenuiAction(action, payload)` / `isGenuiActionText(text)` | `string` / `void` / `boolean` | 渲染器、`TinyRobotChat.vue` |
| `GenuiBubbleRenderer.vue` | props `{ raw: string; enabled: boolean }`，emits `action(action, payload)` | Vue SFC | `contentRendererMatches` |
| `GenuiLightRenderer.vue` | props `{ spec: GenuiSpec }`，emits `action` | Vue SFC | `GenuiBubbleRenderer.vue` |

> 上述均为**本工程自建内部契约**，不涉及后端 API。code 步若需调整，须先改本文再改实现（铁律 15 契约先行）。

### 5.2 外部接口

**无新增后端接口**。沿用既有：`{agentRoot}/api/v1/uctoo/webmcp/mcp`（MCP）、`/api/v1/uctoo/webmcp/events`（SSE）、`/api/v1/uctoo/mcp/stream`（工具注册）、`streamText` 的 LLM 通道。GenUI 内容全部作为**既有文本消息内的围栏片段**传输，服务端无需感知。

### 5.3 与既有渲染器的接口隔离

新增的 `schema-card` 匹配 `find` 只匹配 `content?.type === 'schema-card'`，与既有 4 条的匹配条件互斥；`priority` 保持一致；`registerContentRenderer` 的 `__key` 去重机制保证不会覆盖既有渲染器（REQ-GENUI-12）。

---

## 6. 存量功能对比表（硬要求：复用 vs 新建）

| 能力 | 存量实现 | 本工程处置 | 新建 / 复用 |
|---|---|---|---|
| 开关 UI | `GenUISwitch.vue` | 原样复用 UI，解除门控 + 加持久化 | 复用 |
| 开关状态模型 | `genUiAble` (`TinyRobotChat.vue:329`) | 复用，接 `useGenuiEnabled()` | 复用 |
| 开关→模型绑定 | `TinyRobotChat.vue:472` `customAgentProvider.isGenuiEnabled = genUiAble` | 复用 | 复用 |
| 协议教学 | `GENUI_CONFIG` (`genui-config.ts`) | 改为条件合并 + 新增本地 section | 改造 + 新建 |
| 片段解析 | `handleSchema.ts` | 复用 `ExtractedBlock`，扩展容错/校验 | 改造 |
| 渲染扩展点 | `contentRendererMatches` / `registerContentRenderer` | 新增 1 条 `schema-card` 匹配 | 改造 |
| 消息自定义片段 | `uiContent` (`useMessageRoles.ts:146`) | 原样复用 | 复用 |
| 发送通道 | `useTinyRobotChat.ts:377 sendMessage` | 原样复用 | 复用 |
| HTML 产物渲染 | `HtmlArtifact.vue`（iframe 沙箱） | **不动** | 复用（回归基线） |
| 图片 / 评审 / 链接渲染器 | `BubbleImageRenderer` / `ReviewCard` / `linkifyTextNodes` | **不动** | 复用（回归基线） |
| 0.5.1 兼容 shim | `tiny-robot-kit-shim.ts` + Vite alias L80-83 | **不动、不回退** | 复用 |
| genui Vite alias | `vite.config.base.ts` L67/72/76 | 阶段 2 重定向到切片入口 | 改造 |
| 后端片段字段 | `aip_interaction_message.artifact/data_items` | 复用，**不建表列** | 复用 |
| 官方 GenUI 渲染 | 快照存在但**无渲染器接线** | 阶段 2 以 renderer-only 切片接入 | 新建（采纳上游实现） |
| JSON 自愈 / 规模上限 / 白名单 | 无 | 新建纯 TS 模块 | 新建 |
| action 回传协议 | 无 | 新建 | 新建 |
| React / dsh-genui 组件层 | 无（也不应有） | **明确不引入** | — |

---

## 7. 「能不能实际跑起来」判定与 POC 准入（REQ-GENUI-10）

### 7.1 判定结论

| 接入形态 | 判定 | 依据 |
|---|---|---|
| 整包 `@opentiny/genui-sdk-vue` | ❌ **仍跑不起来** | 上游 HEAD 与本地 `frameworks/vue/package.json` 逐字一致（1.0.0 / tiny-robot 0.3.3）；`index.ts:8` import 空 submodule `tiny-schema-renderer`；两轮同步未改 framework |
| 阶段 1 纯 Vue 轻量渲染器 | ✅ **确定可跑** | 零新增 npm 依赖；只用已有 Vue 3 + `@opentiny/vue@^3.32.0` + 既有 `contentRendererMatches` 扩展点 |
| 阶段 2 renderer-only 切片 + 官方 GenuiRenderer | ✅ **有条件可跑** | §5.8.5 实测 renderer 子树零 `@opentiny/tiny-robot*` 导入；`ThemeProvider` 0.5.1 有导出；剩余 3 个待验证点见下表 |

### 7.2 T-01 POC 冒烟验证表（阶段 2 准入）

| # | 验证项 | 方法 | 通过判据 | 失败回退 |
|---|---|---|---|---|
| V1 | `@opentiny/tiny-schema-renderer` 能否在 Vite 6 / Vue 3.5 下解析，版本与 `RENDERER_SETTINGS_KEY` / `SchemaRenderer` 契约是否匹配切片 | 临时安装 + 最小 Vite 页面挂 renderer 切片渲染一张卡片 | 编译通过且浏览器出卡片 | 停在阶段 1 |
| V2 | `genui-sdk-core@0.0.1` 依赖（flat / jsondiffpatch / jsonrepair / radash / zod / zod-to-json-schema）能否在 web-admin 依赖树解析 | 仓库根 `pnpm install` + import 冒烟 | 无解析错误 | 停在阶段 1 |
| V3 | materials 子集与 `@opentiny/vue ^3.32.0` 是否兼容 | 渲染 Button / Table / Form 各一张 | 无运行时报错 | 缩减 materials 子集或停在阶段 1 |
| V4 | `GENUI_CONFIG` low-code schema 经 `resolveGenuiSpec` 后能否被 `GenuiRenderer` 消费 | 喂 `genui-config.ts:35-65` 的示例 schema | 渲染出「选择用户」卡片 | 停在阶段 1 或调整协议适配层 |
| V5 | 开关打开后 `baseURL` 不被切到未配置的 `genuiUrl` | 抓 `streamText` 请求目标 | 请求仍指向既有后端 | 修正 T-04 注入逻辑（P0） |
| V6 | 既有 4 类渲染器 + `HtmlArtifact` 回归 | 逐条触发 | 行为与改造前一致 | 阻断发布 |

> POC 结论必须写回 `research.md` / 本表 / `tasks.md` 修订记录，作为是否进入阶段 2 的依据。

---

## 8. 安全设计

见 §3.8。补充：阶段 2 引入的 `@opentiny/tiny-schema-renderer` 若含表达式求值能力，必须确认其是否使用 `eval` / `new Function`；若使用，需在 `genui-fence.ts` 前置过滤 `JSExpression` 节点后再交给官方 renderer（V4 增加安全断言）。

## 9. 性能设计

| 指标 | 目标 | 手段 |
|---|---|---|
| 首个 GenUI 卡片出现 | 流式期间 ≤300ms（自围栏闭合起） | 部分 JSON 解析 + 已闭合节点先渲染 |
| 解析开销 | 单条消息 ≤5ms（200 节点内） | 一次前向扫描、硬上限、无正则回溯 |
| 增量渲染 | 流式期间不整树重绘 | 按内容指纹 memo，spec 等价则跳过 |
| 包体积 | 阶段 1 零新增；阶段 2 切片 ≤ 既有 `frameworks/vue` 全量 | 裁剪 materials、排除 `chat/` 与 `legacy-*`、不引低代码引擎栈 |
| 交互回传 | 离散手势立即发；连续手势 300ms 尾沿防抖 | `genui-action.ts` |

## 10. 部署 / 构建配置

- 开发：仓库根 `pnpm --filter ./apps/web-admin dev`（等价根短命令 `pnpm dev:web`）；配置 `config/vite.config.dev.ts` + `vite.config.base.ts`。
- 构建：仓库根 `pnpm --filter ./apps/web-admin build`（等价根短命令 `pnpm build:web`）；配置 `vite.config.prod.ts`。
- **R5 口径**：本工程安装 / 构建统一走仓库根 pnpm（`pnpm@9.7.0` workspace）；`apps/pc-client/.npmrc` 的 `shamefully-hoist=true` 要求 `pnpm install` 只能在根执行，否则会整仓重装，详见 `final-decision.md` §7 三条红线。
- **其它构建路径不覆盖**：`vite.config.preview.base.ts` / `webpack.config.js` / `rspack.config.js` / `farm.config.ts` 都只有 4 条基础 alias，**无法解析 vendored 包**（既有事实）；本工程只保证 Vite dev/prod 主路径，其余路径在文档中标注为已知限制，不扩大改造面。
- **编译 / 类型检查 / 浏览器实测由人工在独立环境执行并回传结果**；AI 不运行 `cjpm build`，也不在开发工具内跑前端全量 build（避免沙箱超时/内存上限）。
- 铁律 16：文档闸口 confirm 后按阶段提交；编译绿 / 测试确认通过才纳入版本管理；不提交构建产物与日志。

---

## 11. 附录

### 11.1 参考文档

| 来源 | 用途 |
|---|---|
| `.codeartsdoer/specs/opentiny_version_sync/spec.md` §0.6 D5 / §0.7 / **§5.8.5** | 立项目的 + renderer-only 切片实测依据 |
| `.codeartsdoer/specs/opentiny_version_sync/2026-11-incremental-sync.md` | 两轮同步实际变更范围 |
| `.codeartsdoer/specs/webmcp-agent-web-operation/spec.md` REQ-OP-08 / §8.2 | 从评估到实装的阶段边界 |
| `specs/multimodal-native-chat/spec.md` L44 | 不换 GenuiChat 的边界 |
| `apps/web-admin/docs/tiny-robot-upgrade-0.5.1.md` | 0.5.1 API 破坏清单 |
| `apps/web-admin/docs/opentiny-dsh-genui-plugin.md` | 文章（效果参照） |
| `D:\UCT\products\gitcode\opentiny\dsh-genui\src\shared\*`、`src\plugin\index.ts`、`src\client\i18n\zh.ts`、`SKILL.md` | 协议 / 开关 / 回传 / 教学机制参照（React 组件层不复用） |
| `D:\UCT\products\gitcode\opentiny\genui-sdk\packages\frameworks\vue` | 阶段 2 切片来源 |
| `apps/web-admin/config/vite.config.base.ts` | alias / optimizeDeps 现状 |

### 11.2 已知偏差与风险

| 风险 | 等级 | 缓解 |
|---|---|---|
| 上游 genui-sdk 长期不升级 framework 依赖 | 中 | 不等待上游；renderer-only 切片 + 阶段 1 兜底 |
| `GenuiRenderer` props / injection token 未逐行实测 | **高** | T-01 前必须读源码确认（铁律 8），未确认不得进入 code 步 |
| `TinyRobotChat.vue` 覆盖导致本地修复回退 | **高** | 源码级增量，禁止整文件替换 |
| 阶段 2 materials 体积/版本 | 中 | 裁剪子集 + V3 实测 |
| 双入口配置漂移 | 中 | 单一 `genui-enabled.ts` + 同轮改造 |
| `JSExpression` 注入面 | 高 | 阶段 1 禁用；阶段 2 前置过滤 + 官方受控白名单 |
| 非 Vite 构建路径无 genui alias | 低 | 文档标注为已知限制，本工程不扩大范围 |

### 11.3 变更历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| 1.0 | 2026-11-05 | SDD design 步 | 初始版本：双阶段路线、版本对齐矩阵、接线契约、POC 准入表 |
| 1.1 | 2026-11-05 | 主 agent 补充研究（R3） | 追加 §12 路线修订层：正确的 dsh-genui、npm 1.4.0 发布线、路线 C、alias 前缀匹配风险；**未改上文主体设计**，待 gate-design 决策 |

---

# 12. 补充研究后的路线修订（R3 / 2026-11-05）

> **性质**：建议层，不是已生效的变更。用户重新 clone 了正确的 `dsh-genui`；主 agent 亲跑补充研究，完整证据见 `research-dsh-genui-official.md`。
> **红线**：§1~§11 主体设计**保持不动**，双阶段结构不变，12 个 REQ 编号不变；本节只登记「事实修正」「新增备选路线」「必须避坑点」「POC 判据改写」。
> **状态（R3 原文，已失效）**：待 gate-design 复核；是否生效取决于 §12.6 的 D1~D4 决策。
> **R4 注（2026-11-05）**：D1~D4 已拍板，**§12（含 §12.6）由 §13 定稿生效层覆盖**；阶段 2 定名路线 F、隔离定方案 B。权威源 `final-decision.md`。

## 12.1 事实修正（影响 §3.2 版本矩阵与 §3.1 路线 D）

| # | 上文位置 | 修正 |
|---|---|---|
| F1 | §3.1 路线 D、`README`/`research` 的 dsh-genui 描述 | 当前 `D:\UCT\products\gitcode\opentiny\dsh-genui` 已是 **`dsh-genui@0.3.1`**（github.com/lhuans/dsh-genui，HEAD `e97733f`），Vue 3.5 渲染 + React 18 宿主插件，`package.json:88-91` 有 4 个 `@opentiny/*` 依赖。上文「`@changfenhuang/dsh-genui@0.15.0` / 自研 `dsh-ui` / 零 `@opentiny`」只对 R1 误拿的旧 clone 成立。**「不引 React / 不搬 DSH Cordis 宿主」的否决结论仍成立**，但理由应改为「宿主层不适用」，而非「整个项目不可参考」。 |
| F2 | §3.2.2「两个同步周期的实际影响」 | 「上游源码树 `package.json` 仍是 1.0.0」这一观察没错，但**不能据此推出「GenUI SDK 没升级」**：源码树 `version` 滞后于 npm 发布线。registry 正式版 `@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0` 已发布（`log/opentiny-update.md:28-39` 的 `1.4.0-feature-github-action-test.*` tag 为同一发布线证据；`dsh-genui/pnpm-lock.yaml:4381-4397` 与 npm packument 互证）。**但 1.4.0 仍钉死 tiny-robot `0.3.3`×3 / `@opentiny/vue ~3.31.0`，「冲突根因未消解」这一半结论保持。** |
| F3 | §3.2.1 版本对齐矩阵 | 需补「npm 正式 1.4.0」一列；`tiny-schema-renderer@1.0.0-beta.6` 在 1.4.0 中是 **devDependency**（不是运行时依赖），很可能已内联进 `dist/`，运行时是否需独立安装**未验证**，从「既定阻塞」降为 POC 判据。`genui-sdk-core@1.4.0` 与 materials@1.4.0 **均不依赖 tiny-robot**；钉死 0.3.3 的只有 `genui-sdk-vue`，耦合集中在 `chat/` 子树。 |
| F4 | §3.2.2 结论「整包接入仍跑不起来」 | 对**本地 vendored 源码快照**仍成立（`find` 实测无任何 `dist/` 目录、`projects/tiny-schema-renderer/` 空、根 `index.ts:8` 直接 import 该包）。但对 **npm 1.4.0 发行包**不成立：官方 subpath `./renderer` 不走根入口那条 import，`dsh-genui@0.3.1` 已实证跑通。§7.1 判定表应区分这两种「整包」。 |
| F5 | §11.1 参考文档路径 | `src/shared/*`、`src/plugin/index.ts`、`src/client/i18n/zh.ts` 是**旧 clone** 的路径，当前仓库不存在；应换成 `src/client/{split-assistant-text.ts,genui-card-element.ts,GenuiVueCard.tsx,load-genui-runtime.ts,prompt-mode-copy.ts}` 与 `src/{index.ts,authoring-prompt.ts,prompt-control.ts,prompt-mode.ts}`。 |
| F6 | §9 性能表「materials 约 722K」 | 权威值：materials@1.4.0 `unpackedSize 283593`（14 文件）、core@1.4.0 `175906`、genui-sdk-vue@1.4.0 `18132881`（42 文件）。旧估值作废。 |

## 12.2 官方 subpath 与渲染器契约（可销项 §3.6.3 铁律 8 提醒）

`src/client/genui-card-element.ts:9-17,55-66` 给出可直接使用的接线，registry packument 证实这些子路径在 1.4.0 正式存在：

```ts
import { GenuiConfigProvider } from '@opentiny/genui-sdk-vue/config-provider'
import { GenuiRenderer } from '@opentiny/genui-sdk-vue/renderer'
import type { ICustomAction } from '@opentiny/genui-sdk-vue/renderer'
import { plusMaterials } from '@opentiny/genui-sdk-materials-vue-opentiny-vue/materials'
import { genPrompt } from '@opentiny/genui-sdk-core'
import { materialsMeta, miniMaterialsMeta, plusMaterialsMeta } from '@opentiny/genui-sdk-materials-vue-opentiny-vue/meta'

h(GenuiConfigProvider, { materials: plusMaterials, id, theme }, {
  default: () => h(GenuiRenderer, {
    content, generating, isJsonComplete, customActions,
  }),
})
```

- `GenuiRenderer` props：`content` / `generating` / `isJsonComplete` / `customActions`
- `GenuiConfigProvider` props：`materials` / `id` / `theme('light'|'dark')`
- `exports`：`./renderer`、`./config-provider`、`./chat`、`./legacy-*`、`./transform-jsx`、`./code-generator`；materials `./meta`、`./materials`；core 仅根导出

**§3.6.3 第 296 行「props 名与 injection token 本轮未逐行实测，code 步前必须复核」可以销项**（已由上述源码 + registry 双向核实）。本地快照 `frameworks/vue/package.json` 的 `exports` 也列了 `./renderer` / `./config-provider`，但都指向 `dist/`，而 vendored 树无 `dist/`、core 与 `tiny-schema-renderer` 是 `workspace:*` —— 这正是 R1 必须走源码切片的原因，也是路线 C 改用 npm 包后消失的问题。

## 12.3 新增备选路线 C（阶段 2 主推候选，待 D1 决策）

| 项 | 路线 B（R1 现状） | **路线 C（R3 建议）** |
|---|---|---|
| 渲染实现 | 手工 vendor `src/renderer/*` + `config-provider/*` + `chat/useChat.ts` + `chat/i18n/*`，自建切片入口 | npm 依赖 `@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0`，直接 subpath import |
| 维护成本 | 需随上游手工同步源码、本地补丁易漂移 | 版本号锁定，随 npm 升级 |
| 依赖 | 需 npm 装 `tiny-schema-renderer` | 三包 + 可能的 `tiny-schema-renderer`（devDep 待 POC） |
| 冲突面 | 切片不含 `tiny-robot*` 导入，绕开 | 依赖树仍有 0.3.3×3，但运行时模块图不含；需 resolve 分流 |
| 协议 / 开关 / 回传 | R1 设计 | 全部不动（阶段 1 产出零浪费） |
| 风险 | 源码切片与上游 1.4.0 API 可能已经漂移 | 0.3.3 与宿主 0.5.1 双版本并存、`@opentiny/vue 3.31` vs `^3.32` 样式冲突未实测 |

配套四项**必须同时解决**：
1. **alias 前缀匹配陷阱**：`config/vite.config.base.ts:67-68` 是字符串 `find: '@opentiny/genui-sdk-vue'`，Rollup/Vite alias 按前缀命中，`@opentiny/genui-sdk-vue/renderer` 会被拼成 `.../src/index.ts/renderer` 而解析失败。须改为精确正则匹配根入口，并为 `/renderer`、`/config-provider` 各补显式 alias；或让 genui 包走 node_modules、用 resolve 插件按 importer 分流。（L72/L76 的 core / materials alias 同理。**顺带发现**：`tiny-robot-kit-shim.ts` 用硬编码绝对路径 `D:/UCT/projects/...` 绕过 alias 递归，换机器即失效、私有路径不宜进开源快照，需一并处理。）
2. **prompt 改写**：`genPrompt('Vue', meta, CONTINUE_CHAT)` 之后**必须**过 `adjustAuthoringPrompt` 的四条精确替换（`src/authoring-prompt.ts:30-44`）。官方把「只输出 schemaJson」「总是生成卡片」标为最高优先级，不改写会劫持普通问答；改写还包含防幻觉（禁止断言「已验证/已安装/已生效」，未执行只能写「待执行」）与 Mock 数据须可见标注「示例数据」。`tests/authoring-prompt.spec.ts:16-38` 有对应断言。
3. **action 闭环**：prompt 侧 `IGenPromptCustomConfig.customActions` 声明（`src/index.ts:91-109`）必须与前端 `ICustomAction.execute(params, context)` 同名（`GenuiAssistantNodeView.tsx:59-80`）；`context.state` 自动携带表单状态，回传走 `setDraft + submit()`。这可整体替换 §3.4.3 的 `[genui-action]` 文本协议。
4. **三档白名单**：`miniMaterialsMeta` / `materialsMeta` / `plusMaterialsMeta` 本身就是组件白名单（`tests/authoring-prompt.spec.ts:36-38` 断言 `mini` 不含 `TinyTree`、`plus` 含），可作 §3.8 / REQ-GENUI-09 的现成实现。

## 12.4 建议无条件吸收的实现细节（不依赖 D1）

| 细节 | 证据 | 落到本设计哪节 |
|---|---|---|
| 开关只控 prompt 注入、渲染器常驻；关闭后历史卡片仍渲染 | `prompt-mode.ts:2-10`、`prompt-mode-copy.ts:27` | §3.3 / REQ-GENUI-01 |
| 双格式协议：` ```schemaJson ` 围栏 + `<schemaJson>` 标签 | `split-assistant-text.ts:31-36` | §3.4.1 / §3.5 |
| 流式 / 中断时未闭合围栏产出 `complete=false`，交给 `isJsonComplete=false` | `split-assistant-text.ts:101-117`、`GenuiTextBody.tsx:48-57` | §3.5 / §3.6 |
| 同轮连续多个 schema 块合并为 JSON 数组挂单卡片 | `split-assistant-text.ts:75-97`（注释：多卡片并发挂载会触发宿主流式协调崩溃） | §3.5 |
| runtime 懒加载：单例 in-flight、`customElements.get()` 短路、失败可重试、`requestIdleCallback` 预取 | `load-genui-runtime.ts:14-49`、`tests/load-genui-runtime.spec.ts` | §3.7 降级 / §9 性能 |
| 卡片级降级：加载中 `aria-busy` 占位、失败单张卡片降级不炸整条消息 | `GenuiVueCard.tsx:62-74` | §3.7 |
| 流式 JSON 修复：`repairJson()` + `RepairJsonState.SUCCESS` 决定 `isJsonComplete`；修复失败把原文交回渲染器 | `genui-theme.ts:50-68` | §3.7 |
| 暗色主题：`MutationObserver` 跟随宿主标记；canvas 图表须单独设 `options.theme='cloud-dark'/'cloud-light'` | `genui-card-element.ts:40-53`、`genui-theme.ts:19-43` | §3.6 |
| light DOM 自定义元素（`shadowRoot:false`），TinyVue 弹层 / teleport / 主题 CSS 需全局样式 | `genui-card-element.ts:70-71` | §3.6（若采纳 custom element） |
| 样式 token 桥接 `--tr-*` → `--content-bg` / `--text-color` | `genui-card-host.css` | §3.6 |
| 隔离回归门禁：thin client 不含 `vue` / `@opentiny` 值导入 | `tests/client-bundle-split.spec.ts` | §10 / T-15 |

## 12.5 §7 POC 准入表改写建议

| 原判据 | 改写为 |
|---|---|
| V1 `tiny-schema-renderer` 能否在 Vite 6 / Vue 3.5 下解析，版本契约是否匹配切片 | **官方 `/renderer` subpath 在 Vite 6 / Vue 3.5 / tiny-robot 0.5.1 / `@opentiny/vue ^3.32.0` 下能否解析并渲染一张卡片；并确认 `tiny-schema-renderer` 是否需运行时独立安装**（1.4.0 中为 devDep） |
| V3 materials 与本地 vue 3.32 兼容 | 保留，并补 `@opentiny/vue 3.31` 与 `^3.32` 同图并存的样式冲突检查 |
| V4 `GENUI_CONFIG` low-code schema 能否被 `GenuiRenderer` 消费 | 补：官方 `genPrompt` 产出的 schema 与本地 `GENUI_CONFIG` / `handleSchema.ts` 契约是否一致 |
| §7.1「整包接入仍跑不起来」 | 拆成两行：本地 vendored 源码整包（仍跑不起来）／npm 1.4.0 subpath（**有条件可跑，需 V1' 判定**） |
| §8 安全设计补充 | 补：官方 `adjustAuthoringPrompt` 的防幻觉与 Mock 标注规则；保留 `JSExpression` 前置过滤要求（1.4.0 是否使用 `eval` / `new Function` 未验证） |

## 12.6 需用户拍板（阻塞本节生效）

| # | 决策 | 影响 |
|---|---|---|
| D1 | 是否采纳路线 C 作为阶段 2 主推（替换手工源码切片） | §3.1 / §3.6.3 / T-13 / T-14 |
| D2 | 是否允许新增 3 个 npm 依赖（0.3.3 依赖树进 node_modules） | §3.2 / §9 / §10 |
| D3 | 开关是否从布尔升级为四档 `off/mini/standard/plus` | §3.3 / §3.4.2 / T-03 / T-04 |
| D4 | 隔离形态：自包含 runtime bundle + custom element，还是 Vite resolve 分流 | §3.6 / §10；web-admin 是 Vite/Vue，前者可能不必要地增加构建复杂度 |

> **本轮未验证**：未在 web-admin 安装依赖、未跑前端 build、未做浏览器实测；`lib/genui-runtime.js` 产物未分析。完整待验证清单见 `research-dsh-genui-official.md` §8。
> **红线不变**：阶段 1 保持零新增依赖；不引入 React、不降低 tiny-robot 0.5.1、不新建数据库表/列、不覆盖 `TinyRobotChat.vue`。

---

# 13. R4 定稿生效层（2026-11-05 / 覆盖 §12 建议层）

> **性质**：**生效设计**。用户已拍板 D1~D4 与两条无条件吸收项，§12.6「待用户拍板（阻塞本节生效）」解除；§12 建议层与 §8 / §9 等正文冲突处，**一律以本节 + `final-decision.md` 为准**。
> **权威源**：`final-decision.md`（D4 业界对标评估见其 §2，人工 cmd 见其 §7）。
> **状态**：文档定稿，code 步待执行；本轮已落盘的代码改动见 §13.5。

## 13.1 决策回执

| # | 结论 | 影响正文 |
|---|---|---|
| D1 | **采纳官方**：阶段 2 = npm `@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0` + 官方 subpath import | §3.1 / §3.2 / §3.6.3 / §7.2 |
| D2 | **允许**新增 3 个 npm 依赖，精确锁 `1.4.0` | §3.2 / §9 / §10 |
| D3 | 开关升**四档** `off / mini / standard / plus`，兼容旧布尔持久化 | §3.3 / §3.4.2 |
| D4 | **方案 B：Vite resolve 精确分流 + 同图集成**；不采用自包含 runtime bundle / custom element | §3.6 / §10 |
| 无条件吸收 | 开关语义（prompt-only / 渲染常驻）、解析层三特性 | §3.3 / §3.5 |
| 版本标识 | 10 个子包 `version` → 1.4.0 | §3.2.1 矩阵 |
| 硬编码 | 运行态绝对路径清零 | §3.2.3 / §10 |

## 13.2 命名消歧（必须先看）

| 名称 | R1/R2/R3 含义 | R4 定稿含义 |
|---|---|---|
| **路线 C** | §3.1：纯 Vue 轻量渲染器（零新增依赖） | **不变 = 阶段 1** |
| **路线 B** | §3.1：renderer-only 手工源码切片 | **被路线 F 取代**，不再实施 |
| **路线 C（R3 §12.3 误用）** | 官方 npm 1.4.0 + subpath | **统一改名为路线 F** |
| **路线 F（R4 新增）** | — | **阶段 2**：官方 npm 1.4.0 + `./renderer` / `./config-provider` subpath import |

> 定稿后的阶段结构：**C → F 双阶段**（原「C → B」表述作废）。阶段 1 产出零浪费：协议层 / `find` 匹配 / 回传 / 开关在阶段切换时全部不动。

## 13.3 正文覆盖清单（逐条以本节为准）

| 正文位置 | 原表述 | **R4 生效表述** |
|---|---|---|
| §3.1 决策行「C → B 双阶段」 | 阶段 2 用 renderer-only 切片 | **C → F**；阶段 2 用官方 npm 1.4.0 subpath，手工切片取消 |
| §3.2.1 版本对齐矩阵 | 只列源码树 `1.0.0` 与宿主版本 | 补「npm 发布线 1.4.0」一列；10 个本地子包 `version` 已同步至 1.4.0；`tiny-schema-renderer` 在 1.4.0 是 **devDep**，运行时是否需独立安装降为 POC 判据 V1' |
| §3.2.2「两个同步周期」结论 | 「源码树没变 ⇒ SDK 没升级」 | 该推断**作废**（R3 F2）：源码树 version 滞后于发布线；但「1.4.0 仍钉死 0.3.3×3 / `~3.31.0`、冲突根因未消解」**仍然成立** |
| §3.2.3 构建配置 | L67 alias 指向切片入口；「L80-83 shim 保持不动」 | 三条 genui alias **改精确正则并停用时**，让 npm 包按自身 `exports` 解析；shim polyfill 逻辑不动但 import 来源已改相对路径（§13.5）；补 `resolve.dedupe`；L127-140 `entries` 规则不动 |
| §3.3 开关 | 布尔 + `showGenUISwitch = genuiRenderAvailable` | **四档** `off/mini/standard/plus` + `genuiRenderAvailable` 门控；只控 prompt 注入、渲染常驻；移除 `genuiUrl` 依赖与 `finallyBaseURL` 切换；旧布尔值迁移 |
| §3.4.2 prompt | 手写 `GENUI_CONFIG` 条件注入 | `genPrompt('Vue', meta, customActions)` + 三档 meta，**必须过 `adjustAuthoringPrompt` 四条改写** |
| §3.4.3 / T-10 回传 | `[genui-action]` 文本协议 | **替换为** `ICustomAction.execute(params, context)` + `setDraft + submit()` |
| §3.5 解析层 | 仅 ` ```schemaJson ` 围栏 | 补 `<schemaJson>` 标签、流式未闭合 `complete=false`、同轮多块合并数组挂单卡片 |
| §3.6.3 阶段 2 | vendor 源码切片 + 铁律 8「props 未实测」提醒 | 改为路线 F 接线；**§3.6.3 第 296 行的「props 未逐行实测」提醒可销项**——`GenuiRenderer{content,generating,isJsonComplete,customActions}`、`GenuiConfigProvider{materials,id,theme}` 已由 `dsh-genui/src/client/genui-card-element.ts:55-66` + registry packument 双向核实 |
| §7.1 / §7.2 POC | V1 `tiny-schema-renderer` 能否解析切片 | 改为 V1'~V6'（官方 subpath 解析、Vue 重复实例、3.31/3.32 样式、运行时单例、既有渲染器回归、baseURL 不变），见 `final-decision.md` §7 步骤 6 |
| §9 性能 | materials「约 722K」 | 权威值：materials@1.4.0 `unpackedSize 283593`、core `175906`、vue `18132881`（R3 F6） |
| §10 构建配置 | 只保证 Vite dev/prod 主路径 | 不变；新增 3 个依赖后仍只保证该路径 |
| §11.3 变更历史 | 到 R3 | 追加 R4 行（见 §13.6） |

## 13.4 D4 方案 B 的接线（T-18 执行内容）

1. `config/vite.config.base.ts` L67 / L72 / L76 三条 genui alias 的 `find` 字符串 → 精确 RegExp（`/^@opentiny\/genui-sdk-vue$/` 等），顺序置于 `@opentiny/tiny-robot` 之前；D1 后停用这三条对 vendored 源码的指向。
2. L82 `@opentiny/tiny-robot-kit` alias 保留（0.5.1 shim 仍需要）但改精确正则，避免 `.../dist/index.mjs` 被前缀误拼。
3. 补 `resolve.dedupe: ['vue', '@vue/shared', '@opentiny/vue']`（清单按 POC 微调）。
4. 若 genui 包内部 `import '@opentiny/tiny-robot*'` 被本地 0.5.1 alias 劫持，补**按 importer 分流**的 resolve 插件：importer 位于 `node_modules/@opentiny/genui-sdk-*` 时放行到包自带 0.3.3。
5. `optimizeDeps` 按需调整 `include` / `exclude`；`entries` 固定 `index.html` 的既有规则不动。
6. **业界依据**（本轮核对 `vite.dev/config/shared-options` 原文）：`resolve.alias` 的 `find` 类型为 `string | RegExp`；「The order of the entries is important, in that the first defined rules are applied first」；「When aliasing to file system paths, always use absolute paths」（指 `replacement` 用 `resolve(__dirname,...)` 计算，不是写死盘符）；`resolve.dedupe` 用于强制重复依赖解析到同一副本。
7. **升级通道**：仅当 POC V4'/V5' 出现运行时单例争抢或全局样式污染且 CSS layer 无法隔离，才把 GenUI 卡片子树升级为异步懒加载 chunk + 局部自定义元素隔离；不预先承担自包含 bundle 的成本。

## 13.5 本轮已落盘的代码改动（R4 执行，非文档）

| 文件 | 改动 |
|---|---|
| `apps/web-admin/src/lib/genui-sdk/packages/**/package.json`（10 个） | `version` → `1.4.0`（对齐 npm 发布线）；`benchmarks` / `chat-completions` 无发布版本，保持 `0.0.1` |
| `src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts` | 盘符绝对路径 → 7 层相对路径；保留 `@ts-ignore` 与 polyfill；已验证 `test -f` / `realpath` 通过 |
| `config/vite.config.base.ts:66` | 注释去掉仓外私有路径 |

> **诚实标注**：改 `version` 只是标识对齐，源码内容仍对应上游 git HEAD；D1 生效后 vendored 快照不再进运行时模块图。全树依赖均为 `workspace:*`，改 `version` 不破坏依赖协议；alias 指源码路径、不读 `version`，无解析影响。
> **R7 更新**：3 个官方依赖 `1.4.0` 已安装并三方复核通过（见 `final-decision.md` §7 R7）；**未执行**：`vue-tsc` / build / 浏览器实测 / git 提交（人工步骤见 §7 步骤 2~7）。

## 13.6 变更历史追加

| 版本 | 日期 | 阶段 | 变更 |
|---|---|---|---|
| 2.0 | 2026-11-05 | R4 定稿 | 用户拍板 D1~D4 与两条无条件吸收项；阶段 2 改路线 F、隔离定方案 B、开关升四档；版本标识同步与硬编码清理已落盘；§12 建议层由本节覆盖 |
| 2.1 | 2026-11-06 | R10 code 步 | T-18 最小接线前置（删三条 genui alias / vue-icon+vue-theme 精确正则 / `dedupe: ['vue','@vue/shared']` / `server.fs.allow` 放行根 node_modules）与 T-17 POC 入口合并交付；官方 materials 实测导出 mini/materials/plus 三套，D3 物料侧无需自建；§13.4 第 4 点 importer 分流仍按 V4' 结果决定是否启用 |
| 2.2 | 2026-11-06 | R13 code 步 | `genui6.png` 确认 V1' = `pass`（真实 `tiny-button--primary` DOM）⇒ 阶段 2 准入放行 T-19~T-21。T-21 前两条落盘（`handleSchema.ts`：`<schemaJson>` 标签剥壳 + `complete?: boolean` + 未闭合打 `complete=false`），8 组 Node 自检通过。**新增设计约束**：官方 `repairJson` 对顶层数组返回数组且 `children=null` ⇒ §3.5 的「同轮多块合并为 JSON 数组挂单卡片」与 `GenuiRenderer` 契约冲突，需按 `final-decision.md` §7 R13.4 的 A/B/C 方案拍板后修订本节解析层设计 |
| 2.3 | 2026-11-06 | R14 code 步 | 用户选 **A**（多块 `children` 拍平进单个 `Page` 根），其余接线口径由 AI 按业界最佳实践定稿：四档默认 `standard` + 旧布尔读时迁移；`finallyBaseURL` 恒定（§3.3 P0 销项）；prompt 改由 `genPrompt` + 四条改写**追加**到 system，`GENUI_CONFIG` 不再注入 `providerOptions`（覆盖 §3.4.2 的条件合并方案）；action 改用官方 `ICustomAction` + `setDraft/submit()`（覆盖 §3.4.3 的自造文本协议）；新增 `GenuiCard.vue` 消费 `complete=false` 并常驻渲染。实现与自检见 `final-decision.md` §7 R14 |
