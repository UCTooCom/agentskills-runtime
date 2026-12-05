# 生成式 UI 聊天集成 — 需求规格说明书（spec.md）

| 项 | 值 |
|---|---|
| 文档 | `spec.md` |
| 关联 research | `research.md`（同目录；调研结论由两个只读子 agent 实测交付，本步直接采信，不重新调研、不臆测） |
| 生成日期 | 2026-11-05 |
| 版本 | 1.0 |
| 状态 | **已定稿（R4 / 2026-11-05）**；§9 为生效修订层，code 步待执行 |
| SDD 阶段 | spec |
| feature_name | `genui-chat-integration` |
| 撰写角色 | `sdd-spec-writer` |
| 遵循模板 | `skills/sdd/templates/spec_template.md`（六节结构）+ `skills/sdd/templates/ears-format.md`（EARS 验收语法） |
| 需求编号空间 | `REQ-GENUI-01` … `REQ-GENUI-12`（固定编号与标题，design.md / tasks.md 逐条引用，不得改动） |
| 本步边界 | 只写 WHAT，不写 HOW；不产出实现代码、不修改其它任何文件 |

**需求缘起（用户原话，原文保留，体现 research 交付的原文精神）**

> 「参考 dsh-genui 制定一个将 genui 在 web-admin 项目中实装用起来的集成方案」
>
> 「之前好像是由于 opentiny 技术栈的各个 sdk 之间版本不匹配没能真正启用 genui，现在已经过了两个上游 opentiny 版本同步周期，试试能不能实际跑起来 genui」
>
> 「如果用户启用了 genui 的开关，那么用户和 agent 的聊天，agent 可以使用 genui 更生动形象的呈现结果」

**承接的历史决策锚点（本工程是这几条的落地工程，事实来自 research，不臆测）**

- `.codeartsdoer/specs/opentiny_version_sync/spec.md` §0.6 **D5「需集成最新版 genui-sdk 到 lib」**、§0.7 原则 3；§5.8.5 给出 renderer-only 切片的实测依据。
- `webmcp-agent-web-operation/spec.md` §8.2 / **REQ-OP-08「GenUI 本阶段只评估不实现」**——本工程承接其"评估后落地"。
- `multimodal-native-chat/spec.md` L44「不把 tiny-remoter 重构替换为 GenuiChat（仅对齐 wire 契约）」——本工程保持该边界。

**重要前提纠正（必须贯穿全文）**

> ⚠️ **R3 前提变更（2026-11-05，主 agent 补充研究）**：用户已重新 clone 正确的 `dsh-genui@0.3.1`（github.com/lhuans/dsh-genui，Vue 3.5 + OpenTiny GenUI SDK 渲染、React 18 宿主插件）。
> 本文档正文 **L33、L77、L126、L164、L257** 处关于「`@changfenhuang/dsh-genui@0.15.0` / 零 `@opentiny/*` 依赖 / 只作机制参照」的表述均属 **R1 旧前提，已作废**；为保留 R1 可追溯性未逐句改写，请以下方 **§8.1 P1** 与 `research-dsh-genui-official.md` 为准。
> 「不引入 React、不搬 DSH Cordis 宿主」的红线**仍然成立**，只是理由改为「宿主层不适用于 web-admin」。12 条 REQ 编号、标题与双阶段结构不变。

用户 clone 的 `D:\UCT\products\gitcode\opentiny\dsh-genui` 实为 `@changfenhuang/dsh-genui@0.15.0`，React 18 + 自研 ```dsh-ui JSON 围栏 + DSH Cordis 宿主 API，**零 `@opentiny/*` 依赖**；npm 上无 scope 的 `dsh-genui`（Vue / OpenTiny 实现）才是文章所述项目，两者不兼容。因此 **dsh-genui 只作为「机制参照」**（fence 协议、开关、action 回传、prompt 教学），**渲染层仍用 web-admin 已有的 OpenTiny GenUI SDK**。

---

**渲染能力的双阶段口径（与 design.md / tasks.md 一致，必须贯穿全文）**

> 本规格中所有出现「renderer-only 切片」处，均指**阶段 2 的目标实现边界**，不是唯一渲染路径。
> - **阶段 1（MVP，确定可跑）**：以零新增 npm 依赖的 Vue 3 轻量渲染器 + 既有 `@opentiny/vue@^3.32.0` 组件白名单，打通「开关 → 协议 → 解析 → 渲染 → 回传」全链路；本阶段**不依赖** genui-sdk / tiny-schema-renderer / materials，因此不受 0.3.3 vs 0.5.1 版本冲突影响。
> - **阶段 2（同功能采纳上游实现）**：在 T-01 POC 通过后，把渲染实现替换为 `@opentiny/genui-sdk-vue` 的 `GenuiRenderer`（**必须采用 renderer-only 切片**），协议层 / `find` 匹配 / action 回传 / 开关全部不变。
> - **回退位**：POC 未通过则停在阶段 1 并视为已交付，不阻塞用户价值。
>
> 依据：`research.md` §四 / §5.2、`design.md` §3.1 / §7、`tasks.md` T-01 / T-13。

# **1. 组件定位**

## **1.1 核心职责**

本组件负责在用户与 Agent 聊天中按开关启用生成式 UI 呈现与界面动作回传，实现结果生动化、可交互的表达闭环。

## **1.2 核心输入**

本组件接收的外部输入（均来自 web-admin 既有骨架，路径相对 `apps/web-admin/`）：

1. **用户的开关操作指令**：来自 `src/lib/webmcp-sdk/packages/next-remoter/src/components/GenUISwitch.vue`，`defineModel<boolean>('genuiEnabled')`，默认 `false`；挂载于 `TinyRobotChat.vue` L72-73。
2. **用户的点击 / 表单交互指令**：用户在气泡内生成式 UI 上触发的 action，经 `src/composable/useTinyRobotChat.ts` L377 `sendMessage(content)`、L368 `send(...msgs)` 进入会话。
3. **Agent 回复文本（含结构化围栏片段）**：来自 `CustomAgentModelProvider.ts` L531 `extractTextAndJson(content.text)` 之后的文本流；围栏类型见 `src/composable/handleSchema.ts`（```schemaJson / ```htmlArtifact / ```artifact / ```html）。
4. **配置输入**：`config.baseURL`、`config.genuiUrl`（决定开关可见性，`TinyRobotChat.vue` L341-348 `showGenUISwitch = !!(config.baseURL && config.genuiUrl)`），以及 `src/config/genui-config.ts` 的 `GENUI_CONFIG`（deepseek prompt，含 `customComponents` / `customExamples` / `customActions`）。
5. **既有消息结构化字段数据**：来自 `src/store/models/uctoo/aip_interaction_message.ts` 已有 `artifact` / `data_items` / `final` / `chunk_index` 字段，作为结构化片段的复用载体。
6. **既有内容渲染器契约**：`TinyRobotChat.vue` L622-703 `contentRendererMatches`（0.5.1 契约 `find(message, content)` + `renderer` + `priority = BubbleRendererMatchPriority.CONTENT - 1`）、L719 `registerContentRenderer(key, renderer)`。

## **1.3 核心输出**

1. **气泡内渲染的生成式 UI**：在聊天气泡内呈现由 `schema-card` 片段渲染出的可点击 / 可填单界面，输出到终端用户。
2. **界面动作回传消息**：把用户 action 组装为用户消息，经 `handleSendMessage`（`TinyRobotChat.vue` L483）/ `handleSendMessageCustom`（L792）回传会话，输出到 Agent 服务端。
3. **开关状态与协议注入结果**：`genUiAble`（L329）、`customAgentProvider.isGenuiEnabled = genUiAble`（L472）、`providerOptions: mergeProviderOptions(..., GENUI_CONFIG)`（L439），输出到请求链路。
4. **结构化片段落库**：复用 `aip_interaction_message.ts` 既有字段存储结构化片段，输出到既有持久化模型（不新建表 / 列）。
5. **降级产物**：解析 / 渲染失败时向用户输出原始 markdown 气泡与可见提示。
6. **可观测日志**：开关变更、协议注入、片段解析、渲染匹配、action 回传、降级触发六环节的结构化日志，输出到运维 / 验证人员。

## **1.4 职责边界**

本组件明确不负责以下事项（防止职责蔓延）：

1. **不把聊天组件替换成 `GenuiChat`**：承接 `multimodal-native-chat/spec.md` L44，仅对齐 wire 契约，不重构 tiny-remoter。
2. **不引入 React**：dsh-genui（`@changfenhuang/dsh-genui@0.15.0`）为 React 18 实现且零 `@opentiny/*` 依赖、与 Vue / OpenTiny 实现不兼容，仅作机制参照，不作为运行时依赖。
3. **不改动 `agentskills-runtime` 后端**：本工程为 web-admin 前端集成，后端不改。
4. **不新建数据库表 / 列**：铁律「复用优先」，结构化片段一律复用 `aip_interaction_message.ts` 既有 `artifact` / `data_items` / `final` / `chunk_index` 字段。
5. **不降低 tiny-robot 版本**：不降低 `@opentiny/tiny-robot-kit@0.5.1`（精确锁），不引入 0.3.3 冲突链。
6. **不覆盖 `TinyRobotChat.vue`**：该文件含多个本地修复，必须源码级增量修改，禁止整体替换。
7. **不改动 `src/components/HtmlArtifact.vue` 的 iframe 沙箱**：完整 HTML artifact 渲染必须保持不受影响（对应 REQ-GENUI-12）。
8. **不实现 dsh-genui 运行时**：不实现其 ```dsh-ui 围栏、DSH Cordis 宿主 API、React 渲染栈。
9. **不写实现方案**：技术选型、切片实现、代码结构属 design 步，本步只定义 WHAT 与可验收红线。

---

# **2. 领域术语**

**生成式 UI（GenUI）**
: 由 Agent 回复中的结构化片段在聊天气泡内渲染出的、可点击 / 可填单的界面，用于比纯文本更生动形象地呈现结果。

**GenUI 开关**
: 用户可切换的布尔开关（`GenUISwitch.vue` 的 `genuiEnabled`，默认 `false`），决定本会话是否启用生成式 UI 输出协议；其可见性由 `showGenUISwitch = !!(config.baseURL && config.genuiUrl)` 决定。
: 备注：别名 `genUiAble`（`TinyRobotChat.vue` L329）、`isGenuiEnabled`（L472）。

**结构化片段 / schema-card**
: `handleSchema.ts` 定义的 `ExtractedBlock = markdown | schema-card | html-artifact` 中的一类，由 ```schemaJson 围栏解析而来，契约形态为 `{componentName:'Page', state, children}` + JSExpression 低代码契约。
: 备注：现状为「已解析但无渲染器」，本工程补齐其渲染能力（REQ-GENUI-04）。

**围栏协议（fence）**
: Agent 回复中以 ``` 代码块承载结构化数据的约定；web-admin 侧识别 ```schemaJson / ```htmlArtifact / ```artifact / ```html。
: 备注：dsh-genui 侧使用 ```dsh-ui JSON 围栏，二者不兼容；本工程仅参照「围栏承载结构化片段」这一机制。

**renderer-only 切片**
: 由 `.codeartsdoer/specs/opentiny_version_sync/spec.md` §5.8.5 实测确认的集成边界：`frameworks/vue/src/renderer/GenuiRenderer.vue` 的 import 面不含任何 `@opentiny/tiny-robot*`，故仅取 `src/renderer/*` + `src/config-provider/*` + `src/chat/useChat.ts` + `src/chat/i18n/*`，不 vendor `chat/` 其余与 `legacy-*`，从而绕开 0.3.3 与 0.5.1 冲突。
: 备注：本规格将其作为「已确认的边界约束」引用，切片实现细节属 design 步。

**组件白名单**
: 仅允许 `GENUI_CONFIG` 声明的 `customComponents` 及 `{componentName:'Page', state, children}` 契约内组件被渲染，白名单外组件一律拒绝。
: 备注：对应 REQ-GENUI-09。

**action 回传**
: 用户在生成式 UI 上的点击 / 表单提交被组装成一条用户消息，经既有 `sendMessage(content)` / `send(...msgs)` 通道回到会话，驱动 Agent 后续回复。
: 备注：机制参照 dsh-genui 的 action 回传，但走 web-admin 既有消息链路。

**气泡内容渲染器契约（0.5.1）**
: `contentRendererMatches`（`TinyRobotChat.vue` L622-703）约定 `find(message, content)` + `renderer` + `priority = BubbleRendererMatchPriority.CONTENT - 1`，并由 `registerContentRenderer(key, renderer)`（L719）注册。
: 备注：本工程新增渲染器必须遵循该契约，不得改动契约本身。

**双聊天入口**
: `TinyRobotChat.vue` 的 `handleSendMessage`（L483）与 `handleSendMessageCustom`（L792）两条发送消息路径。
: 备注：对应 REQ-GENUI-08，两者行为必须一致。

**机制参照（dsh-genui）**
: `@changfenhuang/dsh-genui@0.15.0`（React 18 + ```dsh-ui JSON 围栏 + DSH Cordis 宿主 API，零 `@opentiny/*` 依赖），仅提供 fence 协议、开关、action 回传、prompt 教学四方面机制参照，不进入运行时依赖。
: 易混淆项：npm 上无 scope 的 `dsh-genui` 才是 Vue / OpenTiny 实现的文章所述项目，与用户 clone 的版本不兼容。

**JSExpression 低代码契约**
: `GENUI_CONFIG` schema 中用于表达动态取值 / 简单逻辑的受限表达式约定。
: 备注：禁止据此执行任意脚本（REQ-GENUI-09）。

**降级路径**
: 解析、渲染或依赖加载失败时，把该片段回退为原始 markdown 气泡、保持会话不中断的处理路径。
: 备注：对应 REQ-GENUI-06。

**POC 冒烟验证**
: 以一次「打开开关 → 发消息 → 气泡出现可交互生成式 UI」的最小流程判定 GenUI 能否实际跑起来；该流程在**阶段 1（零新增依赖）即可完成**，其另一职责是作为阶段 2 renderer-only 切片接入的准入判据（V1~V6）。
: 备注：直接回应用户「试试能不能实际跑起来 genui」（REQ-GENUI-10）；阶段 2 失败不否定「跑得起来」的结论，因为阶段 1 已成立。

**uiContent**
: `src/composable/useMessageRoles.ts` 中 assistant / user 均使用的 `customContentField: 'uiContent'`，为承载渲染内容的消息字段。
: 备注：渲染器 `find(message, content)` 匹配的上下文即围绕该字段。

**GENUI_CONFIG**
: `src/config/genui-config.ts` 的 deepseek prompt 配置，含 `customComponents` / `customExamples` / `customActions`，经 `mergeProviderOptions(..., GENUI_CONFIG)`（L439）注入 Agent 请求。
: 备注：开关开启时生效，关闭时不注入（REQ-GENUI-02）。

---

# **3. 角色与边界**

## **3.1 核心角色**

- **终端聊天用户**：在 web-admin 与 Agent 对话；打开 / 关闭 GenUI 开关、查看气泡内生成式 UI、点击按钮或提交表单触发 action 回传。
- **功能验证 / 运维人员**：配置 `config.baseURL` 与 `config.genuiUrl`、执行 POC 冒烟验证、查看六环节可观测日志、判定版本依赖闭环是否达成。

## **3.2 外部系统**

- **Agent / LLM 服务端**：接收经 `GENUI_CONFIG` 注入的请求（开关开启时切换 baseURL，`CustomAgentModelProvider.ts` L160），产出含结构化围栏片段的回复，接收 action 回传消息。
- **TinyRobot 0.5.1 宿主聊天框架**（`@opentiny/tiny-robot-kit@0.5.1`，精确锁）：提供气泡内容渲染器契约、消息通道与开关挂载点，是本组件的宿主。
- **OpenTiny GenUI SDK 渲染运行时（renderer-only 切片）**（`@opentiny/genui-sdk-vue@1.0.0`）：提供生成式 UI 渲染能力；其 `frameworks/vue/src/renderer/GenuiRenderer.vue` import 面不含 `@opentiny/tiny-robot*`。
- **`@opentiny/tiny-schema-renderer`**（npm 已发布 `1.0.0-beta.6`，materials 包体积约 722K）：`frameworks/vue/src/index.ts:8` 直接 import 的 schema 渲染依赖；本地 `src/lib/genui-sdk/projects/tiny-schema-renderer/` 为空目录、`node_modules/@opentiny` 无该包，须走 npm 闭环。
- **dsh-genui 机制参照**（`@changfenhuang/dsh-genui@0.15.0`）：**无运行时接口调用**，仅提供 fence 协议、开关、action 回传、prompt 教学四方面机制参照；与 Vue / OpenTiny 实现不兼容，不进入依赖树。
: 备注：`agentskills-runtime` 后端与数据库不在本组件运行时交互边界内（见 1.4），故不列入本节、不进入上下文图。

## **3.3 交互上下文**

系统上下文图（只展示组件与外部交互，不展示内部结构、不含数据库 / 缓存、不含详细接口参数）：

```plantuml
@startuml
title 生成式 UI 聊天集成 — 系统上下文图
skinparam componentStyle rectangle

actor "终端聊天用户" as User
actor "功能验证 / 运维人员" as Ops

component "GenUI 聊天集成组件\n(web-admin)" as Core

component "Agent / LLM 服务端" as Agent
component "TinyRobot 0.5.1\n宿主聊天框架" as Host
component "OpenTiny GenUI SDK\n渲染运行时 (renderer-only 切片)" as SDK
component "@opentiny/tiny-schema-renderer\n(npm 1.0.0-beta.6)" as Renderer
component "dsh-genui\n(机制参照)" as Ref

User --> Core : 切换 GenUI 开关 / 发送消息 / 点击·填单 action
Ops --> Core : 配置 baseURL·genuiUrl / 冒烟验证 / 查日志

Core --> Agent : 注入 GENUI_CONFIG 的请求 / action 回传
Agent --> Core : 含结构化围栏片段的回复

Core --> Host : 按 0.5.1 契约匹配并注册气泡渲染器
Host --> User : 展示气泡内生成式 UI / 降级 markdown

Core --> SDK : 交付 schema-card 片段请求渲染
SDK --> Renderer : 依赖 schema 渲染运行时
SDK --> Host : 返回可交互界面

Ref ..> Core : 仅机制参照(fence/开关/action/prompt)\n无运行时调用

note right of Core
  agentskills-runtime 后端与数据库
  不在本组件交互边界内(见 1.4)
end note
@enduml
```

---

# **4. DFX 约束**

> 本章前置定义非功能性红线。下列数值为**本规格设定的可验证红线**（最终阈值在 gate-spec 确认），非对既有系统实测值；凡引用既有版本事实处均标注来源 research。每条必须可量化、可验证，禁用「尽量」「适当」等模糊词。

## **4.1 性能**

1. **开关切换时延**：用户切换开关后，切换动作本身主线程阻塞不得超过 1 帧（≤ 16ms）；状态必须在「下一条发出的消息」起生效，且单次会话内状态读取与写入 100% 一致。
2. **片段解析时延**：单条 assistant 回复内结构化片段解析不得阻塞主线程超过 50ms；`schema-card` 解析必须在对应气泡渲染前完成。
3. **渲染规模与首帧**：单个气泡内生成式 UI 节点数上限 200 个，嵌套深度上限 20 层；片段就绪后首帧渲染须在 300ms 内完成；超上限片段必须触发降级（REQ-GENUI-09 / REQ-GENUI-06）。
4. **依赖体积基线**：schema 渲染运行时仅允许一个，`@opentiny/tiny-schema-renderer` materials 包体积以 research 实测约 722K 为基线，禁止重复引入等价渲染依赖。
5. **POC 冷启动**：冒烟流程须在 1 次 `vite` 冷启动 + 1 次页面加载内完成判定，不得要求多轮手工构建。

## **4.2 可靠性**

1. **降级成功率 100%**：解析 / 渲染 / 依赖加载任一环节失败时，必须总是产出可见降级产物（原始 markdown 气泡），白屏率为 0。
2. **降级隔离**：单气泡渲染异常只降级该气泡，同条消息其余气泡正常率 100%。
3. **持久化容错**：开关状态持久化写入失败时回退会话内存态，本次会话功能可用率不降低（与持久化前一致）。
4. **双入口一致率 100%**：`handleSendMessage`（L483）与 `handleSendMessageCustom`（L792）在协议注入、解析、渲染、action 回传上的行为一致率 100%。
5. **既有渲染器回归通过率 100%**：`HtmlArtifact.vue` iframe 沙箱与普通 markdown / `html-artifact` 渲染行为与接入前一致（REQ-GENUI-12）。
6. **会话连续性**：降级发生后用户再次发消息，会话必须正常往返，无残留错误态。

## **4.3 安全性**

1. **组件白名单**：仅渲染 `GENUI_CONFIG` 声明的 `customComponents` 及 `{componentName:'Page', state, children}` 契约内组件；白名单外组件拒绝率 100%。
2. **禁止任意脚本**：`JSExpression` 仅允许受限表达式求值，禁止执行任意 JS / 任意代码；违反时拦截率 100% 并降级。
3. **规模上限**：单片段 JSON ≤ 64KB、节点数 ≤ 200、嵌套深度 ≤ 20；超限拒绝率 100% 并降级。
4. **action 通道约束**：action 载荷必须校验后经既有 `sendMessage(content)` / `send(...msgs)` 通道回传；禁止注入到 `chat/` 子树或绕过消息通道。
5. **沙箱隔离不变**：`HtmlArtifact.vue` 的 iframe 沙箱隔离边界保持不变，生成式 UI 渲染不得削弱该隔离。

## **4.4 可维护性**

1. **日志覆盖 6 环节**：开关变更、协议注入、片段解析、渲染匹配、action 回传、降级触发，每环节 1 条结构化日志，字段至少含会话标识、时间戳、结果（`成功 | 降级 | 失败`）。
2. **可检索性**：开关态、渲染器匹配结果、降级原因必须可在浏览器控制台按会话标识检索。
3. **复用约束**：日志与状态不得新增数据库表 / 列，一律复用 `aip_interaction_message.ts` 既有字段与会话内存态。
4. **增量修改留痕**：对 `TinyRobotChat.vue` 的改动必须为源码级增量，保留其既有本地修复（1.4 第 6 条）。

## **4.5 兼容性**

以下为**版本实测事实（来自 research，本轮亲自核对）**，作为不可违背的兼容红线写入：

1. **GenUI SDK 自身未升级**：本地与上游 genui-sdk HEAD 的 `packages/frameworks/vue/package.json` 完全一致——`@opentiny/genui-sdk-vue@1.0.0` 仍钉死 `@opentiny/tiny-robot{,-kit,-svgs}@0.3.3`、`@opentiny/vue ~3.31.0`、`@opentiny/tiny-engine-builtin-component ^2.6.0`。**两个上游 opentiny 版本同步周期并未让 GenUI SDK 自身升级，版本根因未消解**；不得据此假设「同步周期已解决冲突」。
2. **整包 import 必然失败**：`packages/frameworks/vue/src/index.ts:8` 直接 `import { RENDERER_SETTINGS_KEY } from '@opentiny/tiny-schema-renderer'`；本地 `src/lib/genui-sdk/projects/tiny-schema-renderer/` 为空目录、`node_modules/@opentiny` 无该包 → 整包引入必然解析失败。
3. **宿主版本锁定**：web-admin 根 `package.json` 为 `@opentiny/tiny-robot-kit 0.5.1`（精确锁）、`@opentiny/vue ^3.32.0`、`next-sdk/next-remoter file:` 本地包；**无任何 `@opentiny/genui-sdk-*` 依赖**。禁止降低 0.5.1、禁止引入 0.3.3 冲突链。
4. **renderer-only 切片边界（破解路径）**：据 `.codeartsdoer/specs/opentiny_version_sync/spec.md` §5.8.5 实测，`frameworks/vue/src/renderer/GenuiRenderer.vue` 的 import 面不含任何 `@opentiny/tiny-robot*`，tiny-robot 耦合全在 `chat/` 子树；采用 `src/renderer/*` + `src/config-provider/*` + `src/chat/useChat.ts` + `src/chat/i18n/*` 的切片（不 vendor `chat/` 其余与 `legacy-*`）可绕开 0.3.3 vs 0.5.1 冲突。`ConfigProvider.vue` 用到的 `ThemeProvider` 在 0.5.1 有导出。
5. **依赖闭环**：`@opentiny/tiny-schema-renderer` 须走 npm（已发布 `1.0.0-beta.6`），materials 包体积约 722K。
6. **构建配置现状**：`config/vite.config.base.ts` L67 / L72 / L76 三条 genui alias 已存在但空挂；L80-83 为 tiny-robot-kit 0.5.1 兼容 shim；L127-140 `optimizeDeps.entries` 固定 `index.html`。兼容约束须在这些既有配置上闭环，不得破坏 shim。
7. **外部参照不兼容**：dsh-genui（`@changfenhuang/dsh-genui@0.15.0`）零 `@opentiny/*` 依赖、与 Vue / OpenTiny 实现不兼容，仅作机制参照，不进入依赖树。
8. **接口兼容策略**：新增渲染器必须遵循 `contentRendererMatches` 的 0.5.1 契约（`find(message, content)` + `renderer` + `priority = BubbleRendererMatchPriority.CONTENT - 1`）与 `registerContentRenderer(key, renderer)`，不改动契约本身；`useMessageRoles.ts` 的 `customContentField: 'uiContent'` 保持不变。

---

# **5. 核心能力**

> 按业务模块划分，与用户心智模型对齐；每块含「业务规则 / 交互流程（时序图）/ 异常场景」三个固定子章节。业务规则用「必须 / 应当 / 禁止」并附「触发场景 → 预期行为」验收条件；本节只写 WHAT，路径行号用于锚定**既有契约事实**，实现方案属 design 步。各模块覆盖的 REQ 在第 7 节逐条展开。

## **5.1 生成式 UI 开关与会话模式切换**

覆盖 REQ：REQ-GENUI-01、REQ-GENUI-08（部分）。

### **5.1.1 业务规则**

1. **可见性规则**：必须仅当 `config.baseURL` 与 `config.genuiUrl` 均存在时呈现开关（`TinyRobotChat.vue` L341-348 `showGenUISwitch = !!(config.baseURL && config.genuiUrl)`），默认状态必须为关闭（`GenUISwitch.vue` 默认 `false`）。
   a. 验收条件：用户进入聊天且两项配置齐全 → 开关可见且默认关闭。
   b. 验收条件：仅配置 baseURL、缺 genuiUrl → 开关不渲染。
2. **生效规则**：开关切换必须在「下一条发出的消息」起生效，且状态必须写为 `genUiAble`（L329）并同步到 `customAgentProvider.isGenuiEnabled`（L472）。
   a. 验收条件：用户关→开后发送一条消息 → 该消息按 GenUI 协议发出。
3. **持久化规则**：开关状态必须可持久化，刷新会话后必须保持用户最近一次选择。
   a. 验收条件：刷新页面 → 开关态与刷新前一致。
4. **禁止项**：禁止绕过可见性判定常驻显示开关；禁止在关闭态注入 GenUI 协议。
   a. 验收条件：关闭态发消息 → 请求不含 GenUI schema 约束。

### **5.1.2 交互流程**

```plantuml
@startuml
title 5.1 开关与会话模式切换 — 主干时序
actor "终端聊天用户" as User
participant "GenUI 集成组件" as Core
participant "TinyRobot 0.5.1 宿主" as Host
participant "Agent / LLM 服务端" as Agent

User -> Core : 打开 / 关闭 GenUI 开关
Core -> Core : 判定可见性并写入开关状态
Core -> Host : 同步会话模式(含开关态)
Host --> User : 展示开关当前态
User -> Core : 发送一条消息
Core -> Agent : 按当前开关态发出请求
Agent --> Core : 返回回复
Core --> User : 气泡呈现(GenUI 或普通文本)
@enduml
```

### **5.1.3 异常场景**

1. **开关状态持久化写入失败**
   a. 触发条件：持久化介质不可用或写入异常。
   b. 系统行为：回退到会话内存态，保持本次会话开关可用，并记录一条降级日志。
   c. 用户感知：开关仍可切换、功能不受影响，无阻断弹窗。
2. **配置缺失导致开关隐藏**
   a. 触发条件：`config.genuiUrl` 或 `config.baseURL` 缺失。
   b. 系统行为：不渲染开关、按普通文本会话运行。
   c. 用户感知：界面无开关，聊天照常可用。
3. **会话内频繁切换**
   a. 触发条件：用户在同一会话连续多次开 / 关。
   b. 系统行为：每次发送按「当前开关态」取值，禁止串态。
   c. 用户感知：每次回复协议与当次开关选择一致。

## **5.2 Agent 回复协议协商与结构化片段解析**

覆盖 REQ：REQ-GENUI-02、REQ-GENUI-03。

### **5.2.1 业务规则**

1. **协议注入规则**：开关开启时，必须把 `GENUI_CONFIG`（deepseek prompt，含 `customComponents` / `customExamples` / `customActions`）经 `providerOptions: mergeProviderOptions(..., GENUI_CONFIG)`（L439）注入请求，并按开关态切换 baseURL（`CustomAgentModelProvider.ts` L160）。
   a. 验收条件：开启态发消息 → providerOptions 含 GENUI_CONFIG。
2. **关闭态回退规则**：开关关闭时必须停止注入 `GENUI_CONFIG`，Agent 回复回到普通 markdown 协议。
   a. 验收条件：关闭态发消息 → 请求不含 GenUI schema 约束。
3. **片段切分规则**：收到回复文本后，必须按围栏协议切分为 `ExtractedBlock = markdown | schema-card | html-artifact` 三类（`handleSchema.ts` 识别 ```schemaJson / ```htmlArtifact / ```artifact / ```html），且三类块必须彼此独立、顺序不变。
   a. 验收条件：混合回复 → 三类块各自独立、顺序与原文一致。
4. **结构化解析规则**：```schemaJson 围栏必须解析为 `{componentName:'Page', state, children}` + JSExpression 低代码契约对象；`schema-card` 现状「已解析但无渲染器」，本工程必须补齐其可渲染产物。
   a. 验收条件：合法 ```schemaJson → 产出结构字段可读取的 schema-card 块。
5. **禁止项**：禁止因单个片段解析失败而中断整条回复；禁止改动 `extractTextAndJson`（L531）之外的既有文本提取语义。
   a. 验收条件：非法 JSON 围栏 → 仅该块降级，其余块正常。

### **5.2.2 交互流程**

```plantuml
@startuml
title 5.2 协议协商与片段解析 — 主干时序
actor "终端聊天用户" as User
participant "GenUI 集成组件" as Core
participant "Agent / LLM 服务端" as Agent
participant "TinyRobot 0.5.1 宿主" as Host

User -> Core : 发送消息(开关开启)
Core -> Agent : 注入 GENUI_CONFIG 的请求
Agent --> Core : 流式回复(含结构化围栏片段)
Core -> Core : 按围栏协议切分三类块并解析 schema-card
alt 解析成功
    Core -> Host : 交付 schema-card 待渲染
else 解析失败
    Core -> Host : 交付降级 markdown 块
end
Host --> User : 展示对应气泡
@enduml
```

### **5.2.3 异常场景**

1. **片段 JSON 非法**
   a. 触发条件：```schemaJson 围栏内容非合法 JSON 或不符 `{componentName:'Page', state, children}` 契约。
   b. 系统行为：该块降级为原始 markdown，不中断其余块，记录含原因的降级日志。
   c. 用户感知：该处显示原始文本，会话不报错。
2. **围栏未闭合 / 类型未知**
   a. 触发条件：回复含未闭合围栏或非既有四类围栏。
   b. 系统行为：按普通 markdown 处理，不猜测为结构化片段。
   c. 用户感知：显示纯文本，无异常提示。
3. **关闭态误收到结构化片段**
   a. 触发条件：开关关闭但 Agent 仍返回结构化围栏。
   b. 系统行为：按关闭态协议以普通 markdown 呈现，不启用生成式 UI 渲染。
   c. 用户感知：显示纯文本，与开关态一致。

## **5.3 气泡内生成式 UI 呈现（双阶段渲染能力）**

覆盖 REQ：REQ-GENUI-04、REQ-GENUI-12（部分）、REQ-GENUI-09（部分）。

### **5.3.1 业务规则**

1. **契约匹配规则**：必须按 `TinyRobotChat.vue` L622-703 的 0.5.1 契约 `find(message, content)` + `renderer` + `priority = BubbleRendererMatchPriority.CONTENT - 1` 匹配 `schema-card`，并由 L719 `registerContentRenderer(key, renderer)` 注册渲染器。
   a. 验收条件：`find` 命中 schema-card → 使用 `renderer` 渲染且优先级为 `BubbleRendererMatchPriority.CONTENT - 1`。
2. **集成边界规则**：渲染能力必须按双阶段提供——**阶段 1** 用零新增 npm 依赖的 Vue 3 轻量渲染器（组件白名单 + 禁用 `JSExpression`）保证「确定可跑」；**阶段 2** 在 T-01 POC 通过后采用 renderer-only 切片作为官方实现边界（依据 `opentiny_version_sync/spec.md` §5.8.5：renderer 的 import 面不含 `@opentiny/tiny-robot*`）。两阶段均禁止整包引入 `frameworks/vue` 入口（其 `src/index.ts:8` import 会解析失败，见 4.5 第 2 条）。
   a. 验收条件 1：阶段 1 在无 genui-sdk / tiny-schema-renderer / materials 依赖时 → 气泡仍能渲染可交互生成式 UI。
   b. 验收条件 2：阶段 2 renderer-only 切片构建 → 不出现 0.3.3 与 0.5.1 冲突的解析错误；切片范围越界则自动退回阶段 1。
3. **依赖闭环规则（仅阶段 2）**：`@opentiny/tiny-schema-renderer` 必须走 npm 闭环（版本以 T-01 POC 实测为准，§5.8.5 记 `1.0.0-beta.6`），不得依赖本地空目录 `src/lib/genui-sdk/projects/tiny-schema-renderer/`；阶段 1 不引入该依赖。
   a. 验收条件：阶段 2 依赖树闭环后 → 切片入口的 import 不再因本地空目录解析失败。
4. **沙箱不变规则**：必须保持 `src/components/HtmlArtifact.vue` 的 iframe 沙箱与普通 markdown / `html-artifact` 渲染行为不变。
   a. 验收条件：仅含 ```htmlArtifact 的回复 → 仍走 iframe 沙箱，与接入前一致。
5. **禁止项**：禁止把聊天组件替换为 `GenuiChat`；禁止覆盖 `TinyRobotChat.vue`（须源码级增量）；禁止降低 tiny-robot 0.5.1。
   a. 验收条件：接入后既有聊天组件与 0.5.1 锁保持不变。

### **5.3.2 交互流程**

```plantuml
@startuml
title 5.3 气泡内生成式 UI 呈现 — 主干时序
participant "GenUI 集成组件" as Core
participant "TinyRobot 0.5.1 宿主" as Host
participant "OpenTiny GenUI SDK\n(renderer-only 切片)" as SDK
participant "@opentiny/tiny-schema-renderer" as Renderer
actor "终端聊天用户" as User

Core -> Host : 按 0.5.1 契约匹配并注册渲染器
Host -> Core : find(message, content) 命中 schema-card
Core -> SDK : 交付 schema-card 请求渲染
SDK -> Renderer : 依赖 schema 渲染运行时
Renderer --> SDK : 返回渲染结果
SDK --> Host : 返回可交互界面
Host --> User : 气泡内呈现可点击 / 可填单界面
@enduml
```

### **5.3.3 异常场景**

1. **渲染运行时解析失败**
   a. 触发条件：`@opentiny/tiny-schema-renderer` 未闭环或加载失败。
   b. 系统行为：该气泡降级为原始 markdown，记录降级原因，保持会话不白屏。
   c. 用户感知：显示原始文本气泡，会话可继续。
2. **组件不在白名单 / 含任意脚本**
   a. 触发条件：片段引用 `customComponents` 外组件或含任意 JS。
   b. 系统行为：拦截该片段并降级，记录安全日志。
   c. 用户感知：显示原始文本，无脚本执行。
3. **整包引入导致冲突**
   a. 触发条件：误引入 `frameworks/vue` 整包入口或 vendor `chat/` 冲突子树。
   b. 系统行为：构建期即暴露 0.3.3 vs 0.5.1 冲突，禁止以运行时降级掩盖。
   c. 用户感知：POC 冒烟给出「依赖 / 切片」失败定位，不静默跳过。

## **5.4 界面交互动作回传**

覆盖 REQ：REQ-GENUI-05、REQ-GENUI-08（部分）。

### **5.4.1 业务规则**

1. **动作组装规则**：用户在生成式 UI 上点击按钮或提交表单时，必须把该交互组装为一条用户消息（action 载荷），并经 `useTinyRobotChat.ts` L377 `sendMessage(content)` / L368 `send(...msgs)` 回传会话。
   a. 验收条件：点击 / 提交 → 会话新增一条用户消息，Agent 可据此继续回复。
2. **双入口一致规则**：`handleSendMessage`（L483）与 `handleSendMessageCustom`（L792）上的 action 回传行为必须一致。
   a. 验收条件：分别在两入口回传 action → 会话消息一致。
3. **校验规则**：action 载荷必须校验后方可回传，禁止注入 `chat/` 子树或绕过既有消息通道。
   a. 验收条件：非法 action → 不发送、不崩溃、提示可见。
4. **禁止项**：禁止把 action 直接发往渲染运行时或宿主框架内部；禁止丢失用户可见反馈。
   a. 验收条件：回传失败 → 用户仍见可见提示且消息不丢失。

### **5.4.2 交互流程**

```plantuml
@startuml
title 5.4 界面交互动作回传 — 主干时序
actor "终端聊天用户" as User
participant "GenUI 集成组件" as Core
participant "TinyRobot 0.5.1 宿主" as Host
participant "Agent / LLM 服务端" as Agent

User -> Host : 点击按钮 / 提交表单
Host -> Core : 触发界面动作
Core -> Core : 校验并组装 action 用户消息
alt 校验通过
    Core -> Host : 经既有消息通道回传
    Host -> Agent : 发送 action 消息
    Agent --> Core : 产生后续回复
    Core --> User : 展示后续气泡
else 校验失败
    Core --> User : 给出可见提示(不发送)
end
@enduml
```

### **5.4.3 异常场景**

1. **action 载荷非法**
   a. 触发条件：动作类型不在允许集合或载荷结构不合法。
   b. 系统行为：拒绝回传、记录安全日志、给出可见提示。
   c. 用户感知：界面提示动作未生效，会话不崩溃。
2. **回传通道失败**
   a. 触发条件：既有消息通道发送异常。
   b. 系统行为：保留用户可见提示与消息内容，会话内不丢失，可重试。
   c. 用户感知：可见提示，聊天仍可继续。
3. **Action 引发二次结构化回复**
   a. 触发条件：Agent 对 action 的回复再次含结构化片段。
   b. 系统行为：按 5.2 / 5.3 正常解析与渲染，形成多轮交互闭环。
   c. 用户感知：连续多轮气泡内生成式 UI 正常。

## **5.5 降级、容错与边界守护**

覆盖 REQ：REQ-GENUI-06、REQ-GENUI-09。

### **5.5.1 业务规则**

1. **全链路降级规则**：解析、渲染、依赖加载任一环节失败时，必须把该片段回退为原始 markdown 气泡，白屏率必须为 0（4.2 第 1 条）。
   a. 验收条件：渲染依赖缺失 → 气泡显示原始文本、会话不中断。
2. **降级隔离规则**：单气泡异常必须只降级该气泡，同条消息其余气泡正常率 100%。
   a. 验收条件：单片段渲染异常 → 仅该气泡降级，其余正常。
3. **安全边界规则**：必须执行组件白名单、禁止任意脚本、规模上限（单片段 ≤ 64KB / ≤ 200 节点 / ≤ 20 层深度），违反时必须拦截并降级。
   a. 验收条件：白名单外组件 / 任意 JS / 超限片段 → 拒绝渲染并降级。
4. **会话连续性规则**：降级发生后必须保持会话可继续收发消息，无残留错误态。
   a. 验收条件：降级后再次发消息 → 正常往返。
5. **禁止项**：禁止以静默吞错代替可见降级；禁止因降级削弱 `HtmlArtifact.vue` 沙箱隔离。
   a. 验收条件：任一失败 → 必有可见降级产物且沙箱行为不变。

### **5.5.2 交互流程**

```plantuml
@startuml
title 5.5 降级与容错 — 主干时序
participant "GenUI 集成组件" as Core
participant "TinyRobot 0.5.1 宿主" as Host
participant "OpenTiny GenUI SDK" as SDK
actor "终端聊天用户" as User

Core -> SDK : 请求渲染 / 校验片段
alt 成功
    SDK --> Core : 可交互界面
    Core -> Host : 呈现生成式 UI 气泡
else 片段非法 / 超限 / 依赖失败
    SDK --> Core : 返回失败
    Core -> Core : 拦截并生成降级 markdown 块 + 记录日志
    Core -> Host : 呈现降级气泡
end
Host --> User : 始终有可见气泡(无白屏)
User -> Core : 再次发送消息
Core --> User : 会话正常往返
@enduml
```

### **5.5.3 异常场景**

1. **多环节连续失败**
   a. 触发条件：同一回复内解析与渲染同时失败。
   b. 系统行为：逐气泡降级，全部产出可见 markdown，记录各降级原因。
   c. 用户感知：整条回复以文本呈现，会话不中断。
2. **超限片段**
   a. 触发条件：片段超 64KB / 200 节点 / 20 层深度任一上限。
   b. 系统行为：拒绝渲染并降级，记录安全日志。
   c. 用户感知：显示原始文本，无卡顿、无崩溃。
3. **降级状态残留**
   a. 触发条件：降级后用户立即继续对话。
   b. 系统行为：清除该次错误态，按当前开关态重新走正常链路。
   c. 用户感知：后续消息恢复正常，无「一直降级」。

## **5.6 版本兼容、POC 验证与可观测**

覆盖 REQ：REQ-GENUI-07、REQ-GENUI-10、REQ-GENUI-11、REQ-GENUI-12（回归部分）。

### **5.6.1 业务规则**

1. **版本锁定规则**：必须保持 `@opentiny/tiny-robot-kit@0.5.1` 精确锁与 `@opentiny/vue ^3.32.0` 不被降低或替换；必须记录「GenUI SDK 1.0.0 仍钉死 0.3.3 / ~3.31.0 / ^2.6.0、两个同步周期未消解版本根因」这一事实。
   a. 验收条件：核对 `packages/frameworks/vue/package.json` → 事实被写入兼容约束。
2. **依赖闭环规则**：`@opentiny/tiny-schema-renderer` 必须走 npm（`1.0.0-beta.6`）闭环；三条 genui alias（`vite.config.base.ts` L67/L72/L76）与 0.5.1 shim（L80-83）必须保持可用，`optimizeDeps.entries`（L127-140）不得破坏。
   a. 验收条件：依赖闭环后 → `src/index.ts:8` 的 import 不再因本地空目录解析失败。
3. **POC 判定规则**：必须能经一次冒烟流程判定 GenUI「能否实际跑起来」；失败时必须输出可定位的失败环节（依赖 / 切片 / 渲染）与依据，禁止静默跳过。
   a. 验收条件：冷启动 + 页面加载 → 打开开关发消息后气泡出现可交互生成式 UI，判定「跑得起来」。
   b. 验收条件：冒烟失败 → 给出失败环节与依据，回应「试试能不能实际跑起来」。
4. **可观测规则**：必须对开关变更、协议注入、片段解析、渲染匹配、action 回传、降级触发六环节各输出 1 条结构化日志（会话标识 / 时间戳 / 结果）。
   a. 验收条件：走完一次完整链路 → 六环节日志齐备。
5. **回归规则**：必须保持 `HtmlArtifact.vue` iframe 沙箱与普通 markdown / `html-artifact` 渲染行为与接入前一致。
   a. 验收条件：仅含 ```htmlArtifact 与普通 markdown 的回复 → 渲染结果与接入前一致。
6. **禁止项**：禁止为「跑起来」而降低 0.5.1、禁止引入 React、禁止新建表 / 列、禁止改动 `agentskills-runtime` 后端。
   a. 验收条件：POC 通过后依赖树与后端边界仍满足 1.4 / 4.5。

### **5.6.2 交互流程**

```plantuml
@startuml
title 5.6 版本闭环 / POC 冒烟 / 可观测 — 主干时序
actor "功能验证 / 运维人员" as Ops
participant "GenUI 集成组件" as Core
participant "@opentiny/tiny-schema-renderer (npm)" as Renderer
participant "OpenTiny GenUI SDK (renderer-only 切片)" as SDK
participant "TinyRobot 0.5.1 宿主" as Host

Ops -> Core : 配置 baseURL·genuiUrl 并触发 POC
Core -> Renderer : 校验 npm 依赖闭环
Renderer --> Core : 依赖解析结果
Core -> SDK : 校验 renderer-only 切片可构建
SDK --> Host : 校验 0.5.1 契约匹配
Core -> Core : 汇总六环节可观测日志
alt 冒烟通过
    Core --> Ops : 结论「跑得起来」+ 六环节日志
else 冒烟失败
    Core --> Ops : 结论 + 失败环节(依赖/切片/渲染)与依据
end
@enduml
```

### **5.6.3 异常场景**

1. **依赖解析失败**
   a. 触发条件：`@opentiny/tiny-schema-renderer` 本地空目录、npm 未闭环。
   b. 系统行为：POC 判定失败，输出「依赖」环节与 `src/index.ts:8` / 空目录依据。
   c. 用户感知：验证人员得到明确失败结论，而非静默跳过。
2. **切片引入 0.3.3 冲突**
   a. 触发条件：切片范围越界（vendor `chat/` 冲突子树或整包入口）。
   b. 系统行为：构建期暴露冲突，输出「切片」环节依据。
   c. 用户感知：验证人员得到版本冲突定位。
3. **回归破坏**
   a. 触发条件：接入后发现 `HtmlArtifact.vue` iframe 沙箱或普通 markdown 渲染变化。
   b. 系统行为：判定回归不通过，阻断「跑得起来」结论。
   c. 用户感知：验证人员得到回归失败项。
4. **日志缺失**
   a. 触发条件：六环节中任一环节无结构化日志。
   b. 系统行为：判定可观测不达标，需补齐后方可通过 gate-spec。
   c. 用户感知：验证人员看到缺失环节清单。

---

# **6. 数据约束**

> 本章定义核心领域对象的**逻辑约束**（业务含义 / 取值范围 / 格式 / 关联 / 必填性），不含字段类型、存储方式、索引、外键等实现细节。所有对象复用既有载体，**禁止新建表 / 列**（铁律「复用优先」）。

## **6.1 生成式 UI 结构化片段（schema-card）**

1. **componentName**：必须为契约约定的根组件名 `Page`，取值不得为任意自定义根组件。
2. **state**：必须为该片段的状态对象，承载片段内动态数据；其内容必须可被受限表达式读取，禁止作为任意脚本执行入口。
3. **children**：必须为子组件的有序集合，节点数 ≤ 200、嵌套深度 ≤ 20，且每个子组件必须在组件白名单内。
4. **JSExpression**：必须为受限表达式（低代码契约），仅允许约定的动态取值 / 简单逻辑；禁止任意 JS 或任意代码执行。
5. **围栏标识**：必须来自 ```schemaJson 围栏（与 ```htmlArtifact / ```artifact / ```html 及 dsh-genui 的 ```dsh-ui 围栏区分）。
6. **白名单来源**：允许渲染的组件集合必须来自 `GENUI_CONFIG` 的 `customComponents`，并受 `customExamples` / `customActions` 约束。
7. **规模**：单片段 JSON ≤ 64KB；超限必须被拒绝并降级（REQ-GENUI-09）。

## **6.2 生成式 UI 开关状态**

1. **genuiEnabled**：必须为布尔值，默认 `false`（`GenUISwitch.vue` 的 `defineModel<boolean>('genuiEnabled')`）。
2. **genUiAble**：必须为开关态在会话内的映射（`TinyRobotChat.vue` L329），取值与 `genuiEnabled` 一致。
3. **isGenuiEnabled**：必须为 provider 侧开关态（`customAgentProvider.isGenuiEnabled = genUiAble`，L472），与 `genUiAble` 一致。
4. **showGenUISwitch**：必须等价于 `!!(config.baseURL && config.genuiUrl)`（L341-348），仅当其为真时开关可见。
5. **持久化态**：用户最近一次选择必须可持久化；持久化失败时回退会话内存态，且内存态与可见态一致。
6. **baseURL**：必须为开关开启时 Agent 请求的目标地址（`CustomAgentModelProvider.ts` L160 按开关态切换）。
7. **genuiUrl**：必须为开关可见性的必要配置之一，缺失时开关不可见。

## **6.3 交互动作（action）**

1. **来源**：必须来自用户在已渲染生成式 UI 上的点击 / 表单提交，且动作类型在 `GENUI_CONFIG` 的 `customActions` 允许集合内。
2. **载荷**：必须为一条可校验的用户消息内容，禁止携带任意脚本或白名单外指令。
3. **通道**：必须经 `useTinyRobotChat.ts` L377 `sendMessage(content)` / L368 `send(...msgs)` 回传；禁止注入 `chat/` 子树或绕过消息通道。
4. **一致性**：在 `handleSendMessage`（L483）与 `handleSendMessageCustom`（L792）上，同一 action 必须产生一致的会话消息。
5. **失败可见性**：校验或发送失败时，必须保留用户可见提示，消息在会话内不丢失。

## **6.4 消息与结构化片段持久化（复用 aip_interaction_message）**

> 载体：`src/store/models/uctoo/aip_interaction_message.ts`。以下为**已有字段**，仅复用、不得新建表 / 列。

1. **artifact**：必须可用于承载结构化片段 / 渲染产物；其语义须与既有 artifact 用法一致，不得改变既有写入方含义。
2. **data_items**：必须可用于承载片段内结构化数据项；复用其既有语义。
3. **final**：必须可用于标识该消息是否为最终片段；复用其既有语义。
4. **chunk_index**：必须可用于标识分片顺序；复用其既有语义。
5. **uiContent**：assistant / user 消息均以 `customContentField: 'uiContent'`（`useMessageRoles.ts`）承载渲染内容；渲染器 `find(message, content)` 围绕该字段匹配，不得改动该字段名。
6. **ExtractedBlock 分类**：一条消息内容可被切分为 `markdown | schema-card | html-artifact` 三类块（`handleSchema.ts`），三类块必须互不覆盖、顺序可还原。
7. **禁止项**：禁止新增数据库表、列、索引或外键；禁止覆盖既有字段语义。

## **6.5 气泡内容渲染器契约（0.5.1）**

> 载体：`TinyRobotChat.vue` L622-703 / L719。以下为**既有契约字段**，新增渲染器必须遵循，不得改动契约本身。

1. **find(message, content)**：必须为渲染器匹配函数，命中 `schema-card` 时返回真；不得改变其签名。
2. **renderer**：必须为命中后实际渲染的渲染器，须产出可交互生成式 UI 或降级气泡。
3. **priority**：必须保持 `BubbleRendererMatchPriority.CONTENT - 1`，确保与既有内容渲染优先级不冲突。
4. **registerContentRenderer(key, renderer)**：必须为渲染器注册入口（L719），新渲染器须经此注册，键名唯一。
5. **兼容 shim**：`config/vite.config.base.ts` L80-83 的 tiny-robot-kit 0.5.1 兼容 shim 必须保持可用；L67/L72/L76 三条 genui alias 不得被破坏。

## **6.6 既有渲染产物（html-artifact）**

1. **围栏标识**：必须来自 ```htmlArtifact / ```artifact / ```html 围栏，与 ```schemaJson 片段区分。
2. **渲染载体**：必须由 `src/components/HtmlArtifact.vue` 的 iframe 沙箱渲染完整 HTML artifact，隔离边界不变。
3. **回归约束**：本工程接入后，其渲染结果必须与接入前一致（REQ-GENUI-12）；生成式 UI 渲染不得读写或削弱该沙箱。
4. **共存**：同一条消息内 `html-artifact` 与 `schema-card` 可共存，二者必须分别走各自渲染路径、互不干扰。

---

# **7. EARS 验收需求**

> 本节为 design.md / tasks.md 逐条引用的**权威需求清单**，编号与标题固定，不得改动。每条至少 1 条适用 EARS 句式（英文关键字前缀 + 中文正文），并附「验收条件：触发场景 → 预期行为」。P0 条目至少 2 条验收条件。EARS 关键字：`Ubiquitous` / `Event-driven` / `State-driven` / `Unwanted` / `Optional`。本节共 **30 条验收条件**（P0 6×3 + P1 4×2 + P2 2×2）。

## **REQ-GENUI-01 生成式 UI 开关可见、可切换、可持久化（P0）**

- **Event-driven**：When 用户打开 GenUI 开关，the 系统 shall 在下一条发出的消息起启用生成式 UI 输出协议。
- **State-driven**：While 会话处于 GenUI 开启态，the 系统 shall 在气泡区域持续展示开关为开启状态。
- **Ubiquitous**：The 系统 shall 仅在 `showGenUISwitch`（即 `baseURL` 与 `genuiUrl` 均存在）为真时呈现开关，且默认为关闭。
- **Unwanted**：If 开关状态持久化写入失败，then the 系统 shall 回退到会话内存态并保持本次会话可用。
- 验收条件 1：用户进入聊天且 `baseURL`/`genuiUrl` 均已配置 → 开关可见且默认关闭（`GenUISwitch.vue` 默认 `false`）。
- 验收条件 2：用户点击开关由关→开并发送一条消息 → 该消息按 GenUI 协议发出，且刷新后开关态仍为开。
- 验收条件 3：仅配置 `baseURL`、缺 `genuiUrl` → 开关不渲染（`showGenUISwitch` 为假）。

## **REQ-GENUI-02 开关驱动 Agent 输出协议（P0）**

- **Event-driven**：When 用户在开启态发送消息，the 系统 shall 将 `GENUI_CONFIG` 作为 `providerOptions` 注入本次 Agent 请求。
- **State-driven**：While GenUI 开启态，the 系统 shall 按开关态切换请求 `baseURL`（`CustomAgentModelProvider.ts` L160）。
- **Unwanted**：If 用户关闭开关，then the 系统 shall 停止注入 `GENUI_CONFIG` 并回到普通文本回复协议。
- 验收条件 1：开启态发送消息 → `providerOptions` 含 `GENUI_CONFIG`，prompt 含 `customComponents`/`customExamples`/`customActions`。
- 验收条件 2：关闭态发送消息 → 请求不含 GenUI schema 约束，Agent 回复为普通 markdown。
- 验收条件 3：同一会话内连续切换开关 → 每次发送按当前开关态生效，无串态。

## **REQ-GENUI-03 解析 Agent 回复中的生成式 UI 结构化片段（P0）**

- **Event-driven**：When 收到 assistant 回复文本，the 系统 shall 按围栏协议切分 `markdown | schema-card | html-artifact` 三类 `ExtractedBlock`。
- **State-driven**：While 存在 ```schemaJson 围栏片段，the 系统 shall 将其解析为 `{componentName:'Page', state, children}` 结构化对象。
- **Unwanted**：If 片段 JSON 解析失败，then the 系统 shall 将该片段降级为原始 markdown 且不中断其余片段。
- 验收条件 1：回复含合法 ```schemaJson → 产出 `schema-card` 块且结构字段可读取。
- 验收条件 2：混合回复（markdown + schema-card + html-artifact）→ 三类块各自独立、顺序不变。
- 验收条件 3：非法 JSON 围栏 → 该块降级为 markdown，会话不报错且其余块正常。

## **REQ-GENUI-04 在聊天气泡内渲染生成式 UI（双阶段渲染能力）（P0）**

- **Event-driven**：When 解析产出 `schema-card` 块，the 系统 shall 按 0.5.1 契约匹配并注册渲染器以在气泡内呈现。
- **State-driven**：While GenUI 开启态，the 系统 shall 先以阶段 1 零新增依赖的 Vue 轻量渲染器提供渲染能力；阶段 2（POC 通过后）shall 改用 renderer-only 切片的官方 `GenuiRenderer`，两阶段均禁止整包引入 `frameworks/vue` 入口。
- **Unwanted**：If 渲染运行时解析失败、组件不在白名单或阶段 2 切片不可用，then the 系统 shall 降级为 markdown 气泡或自动退回阶段 1 渲染器。
- 验收条件 1：`find(message, content)` 命中 `schema-card` → 使用 `renderer` 渲染，优先级为 `BubbleRendererMatchPriority.CONTENT - 1`。
- 验收条件 2：阶段 1 在无 genui-sdk / tiny-schema-renderer / materials 依赖时 → 仍渲染出可交互 UI；阶段 2 切片构建 → 不出现 `@opentiny/tiny-robot*@0.3.3` 与 0.5.1 宿主冲突的解析错误。
- 验收条件 3：气泡渲染结果 → 用户可见可点击的生成式 UI，且 `HtmlArtifact.vue` iframe 沙箱不受影响。
- 验收条件 4：阶段 2 POC 未通过 → 自动退回阶段 1，功能仍可用且给出可定位告警。

## **REQ-GENUI-05 界面交互动作回传会话（P0）**

- **Event-driven**：When 用户在生成式 UI 上点击按钮或提交表单，the 系统 shall 组装 action 载荷并经既有消息通道回传会话。
- **State-driven**：While 会话处于 GenUI 开启态，the 系统 shall 将 action 作为一条用户消息送入 `sendMessage(content)` / `send(...msgs)` 链路。
- **Unwanted**：If action 载荷校验失败，then the 系统 shall 拒绝回传并给出用户可见提示。
- 验收条件 1：点击 / 表单提交 → 会话新增一条用户消息，内容为该 action，Agent 可据此继续回复。
- 验收条件 2：双入口（`handleSendMessage` L483 / `handleSendMessageCustom` L792）→ action 回传行为一致。
- 验收条件 3：非法 action → 不发送、不崩溃、提示可见。

## **REQ-GENUI-06 降级与容错（P0）**

- **Unwanted**：If 解析、渲染或依赖加载任一环节失败，then the 系统 shall 降级为普通 markdown 气泡且不出现白屏。
- **State-driven**：While 处于降级态，the 系统 shall 保持会话可继续收发消息。
- **Event-driven**：When 降级触发，the 系统 shall 记录一条含降级原因的可观测日志。
- 验收条件 1：渲染依赖缺失 → 气泡显示原始文本，会话不中断。
- 验收条件 2：单片段渲染异常 → 仅该气泡降级，同消息其余气泡正常。
- 验收条件 3：降级发生后用户再次发消息 → 会话正常往返，无残留错误态。

## **REQ-GENUI-07 版本兼容与依赖闭环（P1）**

- **Ubiquitous**：The 系统 shall 保持 `@opentiny/tiny-robot-kit@0.5.1` 精确锁与 `@opentiny/vue ^3.32.0` 不被降低或替换。
- **Unwanted**：If 构建出现 `@opentiny/tiny-schema-renderer` 解析失败，then the 系统 shall 通过 npm 已发布版本（`1.0.0-beta.6`）闭环该依赖。
- 验收条件 1：核对 `packages/frameworks/vue/package.json` → 「`@opentiny/genui-sdk-vue@1.0.0` 仍钉死 0.3.3 / ~3.31.0 / ^2.6.0、两个同步周期未消解版本根因」的事实被写入兼容约束。
- 验收条件 2：依赖树闭环后 → `src/index.ts:8` 的 import 不再因本地 `src/lib/genui-sdk/projects/tiny-schema-renderer/` 空目录而解析失败。

## **REQ-GENUI-08 双聊天入口一致性（P1）**

- **Ubiquitous**：The 系统 shall 在 `handleSendMessage`（L483）与 `handleSendMessageCustom`（L792）两个入口上保持 GenUI 行为一致。
- **State-driven**：While GenUI 开启态，the 系统 shall 在两入口上采用相同的协议注入、解析、渲染与 action 回传规则。
- 验收条件 1：分别在两入口开启开关发消息 → 协议注入、解析、渲染结果一致。
- 验收条件 2：分别在两入口回传 action → 会话消息一致。

## **REQ-GENUI-09 安全边界（组件白名单 / 禁止任意脚本 / 规模上限）（P1）**

- **Ubiquitous**：The 系统 shall 仅渲染 `GENUI_CONFIG` 声明的 `customComponents` 及 `{componentName:'Page', state, children}` 契约内组件。
- **Unwanted**：If 片段含任意脚本或超出规模上限（单片段 ≤ 64KB / ≤ 200 节点 / ≤ 20 层深度），then the 系统 shall 拦截并降级。
- 验收条件 1：白名单外组件 / 任意 JS → 拒绝渲染并降级，无脚本执行。
- 验收条件 2：单片段超 64KB / 200 节点 / 20 层深度 → 拒绝渲染并降级。

## **REQ-GENUI-10 POC 冒烟验证（判定能否实际跑起来）（P1）**

- **Event-driven**：When 阶段 1 链路打通（无需等待 renderer-only 切片），the 系统 shall 以一次冒烟流程判定 GenUI 能否实际跑起来；同一次 POC shall 同时给出阶段 2 切片接入的准入结论（V1~V6）。
- **Unwanted**：If 冒烟中仍出现版本冲突或解析失败，then the 系统 shall 输出可定位的失败结论（依赖 / 切片 / 渲染）而非静默跳过；阶段 2 失败时 shall 退回阶段 1，不得判定整体「跑不起来」。
- 验收条件 1：冷启动 + 页面加载 → 用户打开开关发消息后气泡出现可交互生成式 UI，判定「跑得起来」（阶段 1 即可达成）。
- 验收条件 2：冒烟失败 → 给出失败环节与依据，回应用户「试试能不能实际跑起来 genui」。
- 验收条件 3：POC 结论回写 `research.md` / `design.md` §7.2 / `tasks.md` 修订记录。

## **REQ-GENUI-11 可观测性（P2）**

- **Ubiquitous**：The 系统 shall 对开关变更、协议注入、片段解析、渲染匹配、action 回传、降级触发六环节各输出一条结构化日志（会话标识 / 时间戳 / 结果）。
- **Event-driven**：When 降级触发，the 系统 shall 记录含降级原因且可按会话标识检索的日志。
- 验收条件 1：走完一次完整链路 → 六环节日志齐备且字段完整。
- 验收条件 2：降级发生 → 日志含可检索的降级原因。

## **REQ-GENUI-12 既有渲染器回归无破坏（P2）**

- **Ubiquitous**：The 系统 shall 保持 `HtmlArtifact.vue` iframe 沙箱与普通 markdown / `html-artifact` 渲染行为不变。
- **Unwanted**：If 接入导致既有渲染产物行为变化，then the 系统 shall 判定回归不通过并阻断「跑得起来」结论。
- 验收条件 1：仅含 ```htmlArtifact 的回复 → 仍走 iframe 沙箱渲染，与接入前一致。
- 验收条件 2：普通 markdown 回复 → 渲染结果与接入前一致。

---

> 契约自检：六节结构（1 组件定位 / 2 领域术语 / 3 角色与边界 / 4 DFX 约束 / 5 核心能力 / 6 数据约束）齐全 + 第 7 节 EARS 验收需求；全文无占位符残留；固定编号 `REQ-GENUI-01` … `REQ-GENUI-12` 与标题未改动；P0 每条 ≥ 2 条验收条件；全部事实来自 research 交付材料与既有文档锚点。状态（R2 自检记录）：待 gate-spec 确认 → **R4 已定稿**，生效修订见 §9。

---

# **8. 补充研究引发的需求修订（R3 / 2026-11-05）**

> **性质**：勘误与建议层。用户重新 clone 了正确的 `dsh-genui`，主 agent 亲跑补充研究（`research-dsh-genui-official.md`）。
> **约束**：本节**不改动**第 1~6 节主体规格、不改动第 7 节的 `REQ-GENUI-01` … `REQ-GENUI-12` 编号与标题，也不改双阶段口径；只登记「前提变更」与「若闸口采纳则需同步修订的验收条件」，保留 R1/R2 可追溯性。
> **状态（R3 原文，已失效）**：待 gate-spec 复核；下列修订**未生效**，需用户拍板 D1~D4 后重跑 spec 步。
> **R4 注（2026-11-05）**：D1~D4 与两条无条件吸收项已由用户拍板，**本节（含 §8.4 决策表）的建议层由 §9 生效层覆盖**；本段保留备查，不再作为执行依据。权威源 `final-decision.md`。

## **8.1 前提变更（影响全文所有「dsh-genui」表述）**

| # | R1/R2 前提 | R3 实证 | 处置 |
|---|---|---|---|
| P1 | 开头第 33 行：`dsh-genui` 是 `@changfenhuang/dsh-genui@0.15.0`，零 `@opentiny/*` 依赖，只作机制参照 | 当前仓库是 `dsh-genui@0.3.1`（github.com/lhuans/dsh-genui），`package.json:88-91` 依赖 `@opentiny/genui-sdk-{core,materials-vue-opentiny-vue,vue}@1.4.0` + `tiny-schema-renderer@1.0.0-beta.6`；Vue 3.5 渲染 + React 18 宿主 | **作废**；改为「机制 + 渲染接线 + 官方 SDK 契约均可参照，DSH Cordis 宿主层不搬」 |
| P2 | 第 4 节 / REQ-GENUI-07 隐含「上游源码树 1.0.0 未变 ⇒ SDK 未升级」 | 上游 git 源码树 `version` 滞后于 npm 发布线；registry 正式版 `@opentiny/genui-sdk-*@1.4.0` 已发布可用（`log/opentiny-update.md:28-39` 的 tag 为同一发布线证据） | **修订**；同时保留「1.4.0 仍钉死 tiny-robot 0.3.3×3 / `@opentiny/vue ~3.31.0`，冲突根因未消解」这一半 |
| P3 | 第 5.3 / REQ-GENUI-04：阶段 2「必须采用 renderer-only 切片」 | 官方 1.4.0 `exports` 已提供 `./renderer`、`./config-provider`、materials `./meta` / `./materials`；`GenuiRenderer` props（`content` / `generating` / `isJsonComplete` / `customActions`）已由 `src/client/genui-card-element.ts:55-66` 实测 | **双阶段结构不变**，阶段 2 实现手段放宽为「官方 subpath import（路线 C）或源码切片」二选一，待 D1 决策 |
| P4 | 第 6.3 节 / REQ-GENUI-05：`[genui-action]` 自造文本协议 | 官方 `ICustomAction`（`execute(params, context)`，`context.state` 自动带表单状态）+ `genPrompt` 侧 `customActions` 声明构成闭环 | **建议替换**，但需 D1 一并决策 |

## **8.2 建议无条件吸收的两条（与架构取舍无关）**

1. **开关语义**（对应 REQ-GENUI-01）：开关只控制 **prompt 注入**，**渲染能力常驻**；关闭后模型按普通对话回答，但**已有卡片仍须正常渲染**（依据 `prompt-mode-copy.ts:27`）。建议给 REQ-GENUI-01 增加一条验收条件：`State-driven`：While 开关关闭且会话中存在历史 `schema-card`，the 系统 shall 继续以生成式 UI 呈现该卡片。
2. **协议健壮性**（对应 REQ-GENUI-03 / 04 / 06）：解析层建议同时兼容 ` ```schemaJson ` 围栏与 `<schemaJson>` 标签；流式 / 中断时尾部未闭合围栏也产出 `complete=false` 片段并交给渲染器；同一轮内连续多个 schema 块合并为 JSON 数组挂单卡片（依据 `split-assistant-text.ts:31-36,75-97,101-117`，注释说明多卡片并发挂载会导致宿主流式协调崩溃）。建议给 REQ-GENUI-03 增加一条 `Unwanted`：If 单轮回复出现多个完整 schema 块，then the 系统 shall 合并为单一卡片片段而非并行挂载多张卡片。

## **8.3 逐条需求影响表（仅登记，不改写）**

| 编号 | 影响 | 若采纳需同步修订 |
|---|---|---|
| REQ-GENUI-01 | 开关语义、四档分档（D3） | 增加「关掉仍渲染历史卡片」验收；若采纳四档，把「可切换」细化为 `off/mini/standard/plus` 与持久化兼容旧布尔字段 |
| REQ-GENUI-02 | prompt 生成方式 | 条件注入的对象从手写 `GENUI_CONFIG` 改为 `genPrompt('Vue', meta, customActions)`，**且必须过 `adjustAuthoringPrompt` 四条改写**，否则官方 prompt 的「只输出 schemaJson / 总是生成卡片」最高优先级会劫持普通问答（`authoring-prompt.ts:30-44`） |
| REQ-GENUI-03 | 双格式 / 流式未闭合 / 多块合并 | 增加 §8.2 第 2 条的验收条件 |
| REQ-GENUI-04 | 渲染实现手段 | 「renderer-only 切片」措辞放宽；`GenuiRenderer` props 契约已实测可写死；补 light DOM（TinyVue 弹层/teleport 需全局样式）与暗色主题（canvas 图表不继承 CSS 变量）约束 |
| REQ-GENUI-05 | 回传协议 | `[genui-action]` → `ICustomAction.execute`；prompt 侧需声明同名 `customActions`；回传走宿主正常发送通道（`setDraft` + `submit`） |
| REQ-GENUI-06 | 降级与容错 | 补：runtime 懒加载单例 in-flight、失败可重试、`customElements.get()` 已定义即短路、加载失败只降级单张卡片不炸整条消息、流式 JSON 用 `repairJson` 修复失败时把原文交回渲染器走其自身错误展示 |
| REQ-GENUI-07 | 依赖闭环 | 版本矩阵补 npm 1.4.0 一列；**`tiny-schema-renderer` 在 1.4.0 是 devDependency**，运行时是否需独立安装改为 POC 判据而非既定阻塞；core / materials 不依赖 tiny-robot 应写入兼容性约束 |
| REQ-GENUI-08 | 双入口一致性 | 无变化 |
| REQ-GENUI-09 | 安全边界 | 官方三档 materials meta（`mini/standard/plus`）本身就是组件白名单，可作现成实现；README.zh-CN.md:220 明确「塞不进 HTML 或脚本」；`genPrompt` 的防幻觉改写（禁止断言未执行动作、Mock 数据须标注「示例数据」）建议纳入 |
| REQ-GENUI-10 | POC 准入 | V1 判据由「`tiny-schema-renderer` 能否解析」改为「官方 `/renderer` subpath 在 Vite 6 / Vue 3.5 / tiny-robot 0.5.1 / `@opentiny/vue ^3.32.0` 下能否解析并渲染一张卡片，且确认 `tiny-schema-renderer` 是否需运行时独立安装」 |
| REQ-GENUI-11 | 可观测性 | 可补 runtime 加载 / 失败重试 / 主题切换三类日志 |
| REQ-GENUI-12 | 回归 | 无变化；额外建议把「thin client 不含 `vue` / `@opentiny` 值导入」作为隔离不被破坏的回归判据（`tests/client-bundle-split.spec.ts`） |

## **8.4 需用户拍板的决策（阻塞本节生效）**

| # | 决策 | 影响章节 |
|---|---|---|
| D1 | 是否采纳路线 C（官方 npm 1.4.0 + subpath import）替换阶段 2 的手工切片 | §5.3、REQ-GENUI-04/05/07/10 |
| D2 | 是否允许新增 3 个 npm 依赖（0.3.3 依赖树进入 node_modules） | §4 DFX 兼容性、REQ-GENUI-07 |
| D3 | 开关是否从布尔升级为四档 `off/mini/standard/plus` | §5.1、REQ-GENUI-01 |
| D4 | 隔离形态：自包含 runtime bundle + custom element，还是 Vite resolve 按 importer 分流 | §5.3、REQ-GENUI-04/07 |

> **红线不变**：不引入 React、不降低 tiny-robot 0.5.1、不新建数据库表/列、不覆盖 `TinyRobotChat.vue`、不改 `agentskills-runtime` 后端。
> **本轮未验证**：未在 web-admin 安装依赖 / 编译 / 浏览器实测；完整待验证清单见 `research-dsh-genui-official.md` §8。

---

# **9. R4 定稿生效层（2026-11-05）**

> **性质**：**生效修订**。用户已拍板 D1~D4 与两条无条件吸收项，本节**覆盖 §8 的「建议层 / 未生效 / 待拍板」表述**；§8 原文保留备查，不再作为执行依据。
> **权威源**：`final-decision.md`（决策回执、D4 业界对标评估、版本同步与硬编码记录、人工 cmd 手册）。
> **不变**：第 1~6 节主体规格、**双阶段结构**、`REQ-GENUI-01` … `REQ-GENUI-12` 的编号与标题一律不改；本节只增补验收条件、改写被决策覆盖的约束。
> **命名消歧**：R3 §12.3 把「官方 npm 1.4.0 方案」称为「路线 C」，与 `design.md` §3.1 阶段 1 的「路线 C 纯 Vue 轻量渲染器」撞名；R4 统一把官方方案命名为**路线 F**。

## **9.1 REQ-GENUI-01 生效增补（无条件吸收：开关语义 + D3 四档）**

- **State-driven**（新增验收，必须满足）：While 开关处于 `off` 且会话中存在历史 `schema-card` 片段，the 系统 shall 继续以生成式 UI 呈现该卡片，不得降级为纯文本或原始 JSON。
- **Ubiquitous**：开关**只控制 prompt 注入**，渲染能力常驻；`CustomAgentModelProvider.ts:160` 的 `finallyBaseURL = isGenuiEnabled ? genuiUrl || baseURL : baseURL` 必须移除——开关开启不得把 `streamText` 请求切到未配置的 `genuiUrl` 托管服务。
- **Event-driven**（四档，D3）：When 用户切换 `off / mini / standard / plus`，the 系统 shall 持久化该档位并据档位决定是否注入 prompt 与注入哪档 materials meta。
- 验收条件 1：关闭开关后重新打开历史会话 → 已生成的卡片仍以 UI 呈现，且不再注入 GenUI 创作提示词。
- 验收条件 2：旧持久化值 `true` → 迁移为 `standard`，`false` → 迁移为 `off`，不得出现未知档位导致白屏。
- 验收条件 3：开启开关前后 `streamText` 的 `baseURL` 保持用户配置的模型地址不变（P0 回归）。

## **9.2 REQ-GENUI-03 生效增补（无条件吸收：解析层三特性）**

- **Ubiquitous**：解析层 shall 同时识别 ` ```schemaJson ` 围栏与 `<schemaJson>` 标签两种承载格式（`split-assistant-text.ts:31-36`）。
- **Unwanted**：If 流式 / 中断导致尾部围栏未闭合，then the 系统 shall 仍产出 `complete=false` 片段并交给渲染器 `isJsonComplete=false`，配合 `repairJson()` 修复；修复失败时把原文交回渲染器走其自身错误展示，不得丢弃整条消息。
- **Unwanted**（新增验收）：If 单轮回复出现多个完整 schema 块，then the 系统 shall 合并为 JSON 数组挂**单张卡片**，不得并行挂载多张卡片（上游注释：多卡片并发挂载会触发宿主流式协调崩溃）。
- 验收条件：三种输入（围栏 / 标签 / 未闭合围栏）各一条用例通过；单轮 3 个 schema 块只渲染 1 张卡片且包含全部内容。

## **9.3 其余需求按 D1~D4 的生效改写**

| 编号 | 生效改写（覆盖 §8.3 的「仅登记」状态） |
|---|---|
| REQ-GENUI-02 | prompt 由 `genPrompt('Vue', meta, customActions)` + 三档 meta 生成，**必须过 `adjustAuthoringPrompt` 四条改写**（防劫持普通问答、防幻觉、Mock 标注「示例数据」）；四档分别对应 `miniMaterialsMeta` / `materialsMeta` / `plusMaterialsMeta` |
| REQ-GENUI-04 | 阶段 2 采用**路线 F**：官方 npm 1.4.0 的 `./renderer` + `./config-provider` subpath import（D1）；`GenuiRenderer` props 固定为 `content / generating / isJsonComplete / customActions`，`GenuiConfigProvider` props 为 `materials / id / theme`；隔离形态为 **D4 方案 B**（同图集成 + Vite resolve 精确分流，不采用自包含 runtime bundle / custom element） |
| REQ-GENUI-05 | `[genui-action]` 文本协议**替换为**官方 `ICustomAction.execute(params, context)`；prompt 侧声明同名 `customActions`，`context.state` 自动携带表单状态，回传走 `setDraft + submit()`（D1 生效） |
| REQ-GENUI-07 | 见 §9.4 版本标识与硬编码约束 |
| REQ-GENUI-09 | 三档 materials meta 本身即组件白名单（`mini` 不含 `TinyTree`、`plus` 含）；`JSExpression` 仍须前置过滤（1.4.0 是否走 `eval` / `new Function` 未验证）；纳入 `adjustAuthoringPrompt` 的防幻觉与 Mock 标注规则 |
| REQ-GENUI-10 | V1 判据改为「官方 `/renderer` subpath 在 Vite 6 / Vue 3.5 / tiny-robot 0.5.1 / `@opentiny/vue ^3.32.0` 下能否解析并渲染一张卡片，且 `tiny-schema-renderer` 是否需运行时独立安装」；新增 V2'~V6'（Vue 重复实例、样式冲突、运行时单例争抢、既有渲染器回归、`baseURL` 不被切换），见 `final-decision.md` §7 步骤 6 |
| REQ-GENUI-12 | 追加隔离不被破坏的回归判据：thin client 不含 `vue` / `@opentiny` 值导入（`dsh-genui/tests/client-bundle-split.spec.ts`）；`HtmlArtifact.vue` iframe 沙箱、0.5.1 图片渲染器不受影响 |

## **9.4 REQ-GENUI-07 新增约束：版本标识同步与无硬编码**

- **Ubiquitous**：本地 vendored `src/lib/genui-sdk/packages/**/package.json` 中，凡 npm 发布线存在对应包的子包，其 `version` shall 与 npm `latest` 一致（本轮实测 **10 个 → 1.4.0**）；npm 无发布的 `benchmarks` / `chat-completions` 保持源码树值 `0.0.1`。
- **Ubiquitous**：**版本标识同步 ≠ 源码内容升级**。本地快照内容仍对应上游 git HEAD；运行时能力以 npm 正式 1.4.0 包为准，禁止以快照 `version` 推断源码新旧。
- **Ubiquitous**：运行态源码（`src/lib/**/*.{ts,tsx,vue,js}` 手写文件）与 `config/` / `scripts/` shall 不含机器相关绝对路径（`[A-Za-z]:[\/]...`）；构建配置的绝对路径须由 `resolve(__dirname, ...)` 计算。自动生成物（`.wxt/types`）由生成工具在本机重建，不进版本库。
- 验收条件 1：比对脚本输出「本地 vs 上游 git 版本一致、本地 vs npm latest 已对齐」。
- 验收条件 2：绝对路径扫描在运行态目录残留 0 处；`git diff --check` 通过。

## **9.5 生效红线（不变）**

不引入 React、不降低 tiny-robot 0.5.1、不新建数据库表 / 列、不覆盖 `TinyRobotChat.vue`、不改 `agentskills-runtime` 后端、不建新表存结构化片段。

> **状态**：本节已定稿生效；`final-decision.md` §8 列出仍未验证项（依赖未装、build 未跑、浏览器未实测）。
