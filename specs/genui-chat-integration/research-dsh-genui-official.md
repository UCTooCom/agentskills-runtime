# 补充研究：正确的 dsh-genui（github.com/lhuans/dsh-genui）

> 文档类型：`research` 步补充研究专报（R3 / 2026-11-05）
> 关联工程：`apps/agentskills-runtime/specs/genui-chat-integration/`
> 状态：**R4 已定稿（事实记录，2026-11-05）**；本轮只补研究事实与建议，不改既有主体方案、不写实现代码。R3 建议项已由 `final-decision.md` 拍板覆盖，本文保留原始证据链备查
> 执行方式：**主 agent 直接读源码 / 跑命令，未派生任何子 agent**（用户明确要求「用主 agent 再补充研究一下」）

---

## 0. 为什么有这份文档

R1 生成工程文档时，用户 clone 到 `D:\UCT\products\gitcode\opentiny\dsh-genui` 的是**另一个同名项目**（`@changfenhuang/dsh-genui@0.15.0`，React + 自研 `dsh-ui` 围栏，零 `@opentiny/*` 依赖）。R1 因此得出「dsh-genui 只能作机制参照、渲染层不可参考」的结论，并写进了 `research.md` §1.2、`spec.md` 开头前提、`design.md` 路线 D、`README.md` 核心结论 1。

用户随后从 <https://www.npmjs.com/package/dsh-genui> 所示的源码仓库 <https://github.com/lhuans/dsh-genui> **重新 clone 到同一目录**。本轮把这个正确项目从头读了一遍，结论是：**R1 的前提已失效，且新项目提供了若干比原方案更干净、且经过真实发布验证的做法**。本文档记录事实、给出建议，并把「哪些旧结论需要改」逐条列出来，供闸口决策。

---

## 1. 仓库身份勘误

### 1.1 实证

| 核查项 | 结果 |
|---|---|
| `git remote -v` | `origin https://github.com/lhuans/dsh-genui.git` |
| `git log --oneline -3` | `e97733f` Merge PR #16 `lhs/official-reasoning-handoff`；`eb67c9b` Merge PR #17 `lhs/npm-publish`；`e2e7b83` ci: manual npm release workflow |
| `package.json:2-3` | `"name": "dsh-genui"`，`"version": "0.3.1"`（**无 scope**） |
| `package.json:9,11` | repository `git+https://github.com/lhuans/dsh-genui.git`；homepage `https://lhuans.github.io/dsh-genui/` |
| `package.json:25-26` | keywords 含 `vue`、`opentiny`、`schemajson` |
| `package.json:88-91` | `@opentiny/genui-sdk-core@1.4.0`、`@opentiny/genui-sdk-materials-vue-opentiny-vue@1.4.0`、`@opentiny/genui-sdk-vue@1.4.0`、`@opentiny/tiny-schema-renderer@1.0.0-beta.6` |
| `README.zh-CN.md:216-220` | 「默认给模型加一段提示词，教它在需要的时候输出一段结构化的 JSON（写在 `schemaJson` 代码块里）……组件本身来自 OpenTiny GenUI SDK 和 OpenTiny Vue 组件库……模型能用的组件是白名单里的那些，它塞不进 HTML 或脚本」 |

**这就是文章《太酷了！装上 OpenTiny dsh-genui 这个插件……》所述项目**，与 web-admin 同为 Vue 3 渲染栈、同样基于 OpenTiny GenUI SDK、同样用 `schemaJson` 围栏。R1 那句「npm 上无 scope 的同名包才是文章所述项目，两者不兼容」对旧 clone 成立，但对**当前目录已不成立**。

### 1.2 与 R1 误拿项目的差别（保留作历史记录）

| 维度 | R1 误拿（已被本次 clone 覆盖） | 本次正确项目 |
|---|---|---|
| 包名 / 版本 | `@changfenhuang/dsh-genui@0.15.0` | `dsh-genui@0.3.1` |
| 渲染栈 | React 18 + 自研 `dsh-ui` JSON 围栏 | **Vue 3.5 + OpenTiny GenUI SDK**（宿主侧是 React 18） |
| `@opentiny/*` 依赖 | 0 处 | 4 个（见上表） |
| 渲染器 | 自研组件 | 官方 `GenuiRenderer` / `GenuiConfigProvider` / `plusMaterials` |
| 可借鉴范围 | 仅机制 | **机制 + 渲染接线 + 官方 SDK 契约** |

### 1.3 但仍是「插件」，不是库

它是 **DeepSeek Harness（DSH）插件**：`package.json:61-74` 的 `dsh.bundle.patch` / `dsh.client.inject` / `dsh.client.platform`，`peerDependencies` 是 `@deepseek-ai/cordis@^4.0.1`、`@deepseek-ai/dsh-client-ui-*`、`react@^18.2.0`，`cordis.patch.yml` 是宿主 profile 补丁。宿主侧 API 不可直接搬到 web-admin，但**与宿主无关的部分**（协议解析、渲染接线、prompt 生成、动作回传、懒加载）是可移植的，见 §4。

---

## 2. 版本事实：R1「两个同步周期没让 GenUI SDK 升级」的判断需要修正

### 2.1 三方互证（本轮亲自核对）

| 来源 | `@opentiny/genui-sdk-vue` | tiny-robot×3 | `@opentiny/vue` | `tiny-schema-renderer` |
|---|---|---|---|---|
| 本地 vendored 源码 `src/lib/genui-sdk/packages/frameworks/vue/package.json` | `1.0.0` | `0.3.3` ×3 | `~3.31.0` | `workspace:*`（`projects/` 空目录） |
| 上游 git `genui-sdk` HEAD（`1462ef6c`）同文件 | `1.0.0`（与本地逐字一致） | `0.3.3` ×3 | `~3.31.0` | `workspace:*`（devDep） |
| **npm registry 正式版**（`registry.npmjs.org/@opentiny/genui-sdk-vue/1.4.0`） | **`1.4.0`** | `0.3.3` ×3 | `~3.31.0` | **`1.0.0-beta.6`，且是 devDependency** |
| `dsh-genui@0.3.1` devDependencies | `1.4.0`（core / materials / vue 三件） | — | — | `1.0.0-beta.6` |
| `dsh-genui/pnpm-lock.yaml:4381-4397` | `1.4.0` 依赖树 | `0.3.3` ×3 | `3.31.0` | `1.0.0-beta.6` |
| web-admin 根 `package.json` | **无任何 genui-sdk 依赖** | `tiny-robot-kit 0.5.1`（精确锁） | `^3.32.0` | 无 |

npm registry 还直接证实了两个关键导出与体积：

- `@opentiny/genui-sdk-vue@1.4.0` 的 `exports` 含 `"./renderer"` → `./dist/renderer.js`、`"./config-provider"` → `./dist/config-provider.js`、`"./chat"`、`"./legacy-*"`、`"./transform-jsx"`、`"./code-generator"`；`unpackedSize: 18132881`（42 文件）。
- `@opentiny/genui-sdk-materials-vue-opentiny-vue@1.4.0` 的 `exports` 含 **`"./meta"`** 与 **`"./materials"`**（`./dist/meta.js` / `./dist/materials.js`）；`unpackedSize: 283593`（14 文件）；依赖约 50 个 `@opentiny/vue-*@~3.31.0`，**不含 tiny-robot**。
- `@opentiny/genui-sdk-core@1.4.0` 只有根导出 `./dist/index.js`；`unpackedSize: 175906`；依赖 `zod / flat / radash / jsonrepair / jsondiffpatch / zod-to-json-schema`，**不含 tiny-robot**。

### 2.2 为什么 R1 会判错（方法论纠正）

R1 用「上游 git 源码树 `packages/frameworks/vue/package.json` 仍是 `1.0.0`、与本地快照逐字一致」推出「两个同步周期没让 GenUI SDK 升级」。这个推理**不成立**：上游源码树里的 `version` 字段滞后于 npm 发布线。

`apps/web-admin/log/opentiny-update.md:28-39` 记录了 `git pull` 拉到的一批 tag：`@opentiny/genui-sdk-{core,vue,react,materials-*}@1.4.0-feature-github-action-test.{1,4}`；`dsh-genui` 的 `package.json:88-91` 与 lockfile 则证明**正式 `1.4.0` 已经发布到 npm 且可用**。R1 当时把这些 tag 当成「测试预发布、与本地无关」略过了，实际它们是同一条发布线的证据。

### 2.3 修正后的结论（回答用户「试试能不能实际跑起来」）

1. **版本冲突根因依然存在**：npm 正式版 `1.4.0` 仍钉死 tiny-robot `0.3.3`×3 与 `@opentiny/vue ~3.31.0`，与 web-admin 的 `0.5.1` / `^3.32.0` 不一致。所以「等同步到版本匹配」这条路仍等不到。
2. **但「SDK 不可用」这个结论不成立**：官方 1.4.0 三个包 + `tiny-schema-renderer@1.0.0-beta.6` 已在 npm 上闭环，`dsh-genui@0.3.1` 已发布并在真实宿主里跑通（README 三张实机截图 + 12 个 vitest 用例）。**这是「GenUI 能跑起来」的实证，不再只是理论推断。**
3. **冲突只落在依赖树，不必然落在运行时模块图**：core / materials 两个包都**不依赖 tiny-robot**；钉死 0.3.3 的只有 `genui-sdk-vue`，且耦合集中在 `chat/` 子树。只 import `/renderer` + `/config-provider` 时，运行时不会加载 0.3.3 的聊天组件。
4. **R1 的「renderer-only 切片」方向正确，但实现手段可以更干净**：不必手工复制源码再自建入口，直接走官方 npm 包的 subpath exports 即可（详见 §4.1）。

---

## 3. 架构：三层拆分与「隔离」手法

### 3.1 三层与关键文件

| 层 | 职责 | 关键文件 |
|---|---|---|
| Host（Node / Cordis） | 注入 system prompt 分档、注册 HTTP 路由、持久化开关 | `src/index.ts`(210 行)、`src/prompt-control.ts`(245)、`src/authoring-prompt.ts`(44)、`src/serve-genui-runtime.ts`(47)、`cordis.patch.yml` |
| Thin client（React，随宿主加载） | 解析 assistant 文本、挂 `<dsh-genui-card>`、开关 UI、动作回传 | `src/client/index.ts`、`GenuiAssistantNodeView.tsx`(272)、`GenuiTextBody.tsx`(60)、`GenuiVueCard.tsx`(80)、`split-assistant-text.ts`(121)、`prompt-toggle-button.tsx`(213)、`load-genui-runtime.ts`(49) |
| Runtime（Vue 3.5，按需加载） | 定义自定义元素、承载 GenuiRenderer 与整条 0.3.3 依赖链 | `src/client/genui-runtime.ts`(7)、`genui-card-element.ts`(80)、`genui-theme.ts`(69)、`genui-card-host.css`(14) |

### 3.2 隔离：把 Vue/OpenTiny 打成自包含 ESM

`build/tsdown.client.ts:189-220` 的 `runtimeBundle()` 是整套能跑起来的关键。原文要点：

```ts
// build/tsdown.client.ts:178-183
/**
 * Vue / OpenTiny GenUI custom-element bundle. DSH only serves
 * `/plugins/<id>/client.js`, so this file is a self-contained ESM (no module
 * loader wrapper) that the plugin's Node half exposes at `/dsh-genui/runtime.js`
 * and the thin client loads on demand.
 */
export function runtimeBundle(id, entry, portableCssModuleIds = false): UserConfig {
  return {
    format: 'esm', platform: 'browser', target: 'es2022',
    minify: true, clean: false,
    external: [], noExternal: [/.*/],           // 全量内联，不与宿主共享模块表
    define: { /* NODE_ENV / import.meta.env */ ...vueFeatureFlags() },
    outputOptions: {
      entryFileNames: 'genui-runtime.js',
      codeSplitting: false,                     // 单文件：DSH 没有 asset 路由
    },
  }
}
```

`build/tsdown.client.ts:235-247` 还说明：脱离 Vite 的自包含 ESM 必须显式定义 `__VUE_OPTIONS_API__` / `__VUE_PROD_DEVTOOLS__` / `__VUE_PROD_HYDRATION_MISMATCH_DETAILS__`，否则挂载时抛 `__VUE_PROD_DEVTOOLS__ is not defined`。`tests/client-bundle-split.spec.ts` 把这条做成了构建门禁。

渲染侧用 Vue 3.5 自定义元素隔离（`src/client/genui-card-element.ts:70-77`）：

```ts
/** Vue 3.5: light DOM so TinyVue popovers/teleports and theme CSS work. */
export const DshGenuiCardElement = defineCustomElement(DshGenuiCard, { shadowRoot: false })
```

> 注意是 **light DOM 而非 shadow DOM**：TinyVue 的弹层 / teleport 与主题 CSS 需要全局样式，shadow root 会让它们失效。这条对 web-admin 同样适用。

`src/index.ts:194-209` 由 Node 侧注册 `/dsh-genui/runtime.js` 与 `.map`；`src/client/load-genui-runtime.ts:14-49` 用 `<script type="module">` 注入、单例 in-flight Promise、失败可重试、`requestIdleCallback` 预取。

**对 web-admin 的意义**：隔离的必要性来自「宿主是 React + 已有自己的模块表」，web-admin 是 Vite + Vue，**不一定需要自包含 bundle 与自定义元素**；但「把 0.3.3 依赖链与宿主 0.5.1 模块图隔开」这个思路仍成立，可用更轻的 Vite resolve 分流实现（§7）。

---

## 4. 可直接借鉴的机制（逐项附证据）

### 4.1 官方 subpath import 与渲染器 props 契约 —— 本轮最有价值的一条

`src/client/genui-card-element.ts:9-17`：

```ts
import { GenuiConfigProvider } from '@opentiny/genui-sdk-vue/config-provider'
import { GenuiRenderer } from '@opentiny/genui-sdk-vue/renderer'
import type { ICustomAction } from '@opentiny/genui-sdk-vue/renderer'
import { plusMaterials } from '@opentiny/genui-sdk-materials-vue-opentiny-vue/materials'
import '@opentiny/tiny-robot/dist/style.css'
```

`genui-card-element.ts:55-66` 给出精确 props：

```ts
h(GenuiConfigProvider, { materials: plusMaterials, id, theme: themeMode.value }, {
  default: () => h(GenuiRenderer, {
    content: themedContent.value.content,     // schemaJson 文本或对象
    generating: props.generating,             // 流式生成中
    isJsonComplete: themedContent.value.isJsonComplete,
    customActions: props.customActions,       // Record<string, ICustomAction>
  }),
})
```

- `GenuiRenderer`：`content` / `generating` / `isJsonComplete` / `customActions`
- `GenuiConfigProvider`：`materials` / `id` / `theme('light'|'dark')`

**这把 R1 里「本轮未逐行实测、code 步前必须先确认」的 API 问题直接解决了**（`design.md:296` 铁律 8 提醒可据此销项）。同时说明：官方 `1.4.0` 的 `exports` 已把 `/renderer`、`/config-provider` 做成正式子路径，**R1 设计的「手工 vendor `src/renderer/*` + 自建切片入口」可以简化为官方 subpath import**。

本地快照 `src/lib/genui-sdk/packages/frameworks/vue/package.json` 的 `exports` **也已有** `./renderer`、`./config-provider`，但都指向 `dist/`，而 vendored 树里**没有任何 `dist/` 目录**（本轮 `find` 实测），`core` 与 `tiny-schema-renderer` 又是 `workspace:*`。所以本地快照不能直接 import，只能指源码 —— 这正是 R1 走切片的原因；若改用 npm 1.4.0 就不存在此问题。

### 4.2 协议解析：双格式 + 流式未闭合 + 多块合并

`src/client/split-assistant-text.ts` 是纯函数（无框架依赖），可直接移植：

| 机制 | 位置 | 内容 |
|---|---|---|
| 双格式兼容 | L31-36 | ` ```schemaJson … ``` ` 与 `<schemaJson> … </schemaJson>` 都识别；注释明确「Both formats are common; accepting either prevents silent rendering failures」 |
| 流式未闭合围栏 | L101-117 | `streaming \|\| interrupted` 时，尾部 open fence / open tag 也产出 `{ kind:'schema', complete:false }`，交给 `GenuiRenderer` 的 `isJsonComplete=false` |
| 单轮多卡片合并 | L75-97 | 连续 schema 块合并为 JSON 数组 `'[' + join(',') + ']'`；注释：避免「multiple cards mounted in one turn」导致宿主流式协调崩溃 |
| 位置去重 | L64-73 | fence 先收集、按 index 排序、`lastEnd` 去重，重叠时 backtick 优先 |

`GenuiTextBody.tsx:48-57` 给出 segment → 渲染器的映射：`generating={streaming && !segment.complete}`、`isJsonComplete={segment.complete}`。

> 对照 R1：`handleSchema.ts` 只识别 ` ```schemaJson ` 等 4 类围栏，且**不处理流式未闭合、不合并多块**。这两条是实战踩坑，建议吸收进 `design.md` §3.5 / `REQ-GENUI-03`。

### 4.3 动作回传：用官方 `ICustomAction`，不必自造文本协议

`GenuiAssistantNodeView.tsx:59-80`：

```ts
const customActions = useMemo<Record<string, ICustomAction>>(() => ({
  continueChat: {
    name: 'continueChat',
    description: 'Continue the chat with a follow-up user message.',
    execute: (params, context) => {
      const message = /* params.message */ ...
      let stateJson = '{}'
      try { stateJson = JSON.stringify(context?.state ?? {}) } catch { ... }
      const draft = `${message},相关参数为：${stateJson}`
      inputActions.setDraft(draft)
      inputActions.submit()
    },
  },
}), [inputActions])
```

要点：`context.state` 是卡片当前状态（表单 `formData` 等）；回传方式是 `setDraft(draft) + submit()`，即**走宿主正常发送通道自动发下一轮**，而不是自定义消息文本。

prompt 侧必须同步声明同一个 action（`src/index.ts:91-109`）：

```ts
const CONTINUE_CHAT = {
  customActions: [{
    name: 'continueChat',
    description: 'Continue the conversation (e.g. form submit). Pass a short message only; the host appends the card state (formData, etc.) automatically.',
    parameters: { type: 'object', properties: { message: { type: 'string', ... } }, required: ['message'] },
  }],
} satisfies IGenPromptCustomConfig
```

这构成闭环：**`genPrompt` 声明 action → 模型在 schema 里调用 → 前端注册同名 `execute` → 拼草稿发回对话**。R1 设计的 `[genui-action] <name> 组件数据: <json>` 自造文本协议（`design.md:216`、`tasks.md` T-10）可以整体替换。

### 4.4 Prompt 生成：官方 `genPrompt` + 三档 materials 白名单

`src/index.ts:8-13, 116-118, 130-138`：

```ts
import { materialsMeta, miniMaterialsMeta, plusMaterialsMeta }
  from '@opentiny/genui-sdk-materials-vue-opentiny-vue/meta'
import { genPrompt, type IGenPromptCustomConfig, type IMaterialsMeta }
  from '@opentiny/genui-sdk-core'

function genuiPromptText(meta: IMaterialsMeta): string {
  return adjustAuthoringPrompt(genPrompt('Vue', meta, CONTINUE_CHAT))
}
// texts: { mini: genuiPromptText(miniMaterialsMeta),
//          standard: genuiPromptText(materialsMeta),
//          plus: genuiPromptText(plusMaterialsMeta) }
```

三档 `meta` 本身就是**组件白名单**：`tests/authoring-prompt.spec.ts:36-38` 断言 `mini` 不含 `TinyTree`、`plus` 含 `TinyTree`。`README.zh-CN.md:160` 说明：精简覆盖表单/表格/卡片，标准再加标签页和图表，全量再加树/弹窗等。**这给 `REQ-GENUI-09 安全边界` 提供了一个比手写白名单更可靠的现成实现**，也让 R1 的手写 `GENUI_CONFIG`（`genui-config.ts`）有了官方替代。

### 4.5 必须避坑：`genPrompt` 会劫持普通问答

`src/authoring-prompt.ts:30-44` 的注释说得很直白：

> The SDK marks "emit only schemaJson" and "always make a card" as highest priority, so later rules cannot override them. **The replacements sit in those same sentences.**

它用 4 条精确 `String.replace` 改写最高优先级句子：

| 原句 | 改写后要点 |
|---|---|
| 「除了 schemaJson 之外，不要生成其他任何内容」 | 按任务类型选择：适合卡片才输出围栏；写代码 / 排查问题 / 日常问答直接用文字 |
| 「如果有信息要展示，请主动生成卡片」 | 只有适合用卡片展示才生成；**禁止在 schemaJson 中断言未实际执行的动作**（如「已验证」「已安装」「已生效」），未执行的只能写「待执行」 |
| 「可以使用 Mock 数据来完成会话」 | Mock 数据必须在卡片内用可见文字标注「示例数据」 |
| 「根据用户输入，挑选合适的组件…」 | 加「需要生成卡片时」限定 |

`tests/authoring-prompt.spec.ts:16-38` 把这四条都做成了断言。**若 web-admin 直接照抄 `genPrompt` 而不做这层改写，普通问答会被强行塞进卡片**，这是必须写进设计文档的避坑项。

### 4.6 开关语义：只控 prompt 注入，渲染能力常驻

| 事实 | 位置 |
|---|---|
| 四档 `['off','mini','standard','plus']`，默认 `standard` | `src/prompt-mode.ts:2-10` |
| 「off」的提示文案：**「不注入 Genui 提示词，模型按普通对话回答。已有卡片仍会渲染。」** | `src/client/prompt-mode-copy.ts:27`（英文 L41 同义） |
| 兼容旧布尔字段：`stored.enabled === false` → `off`，其余按 fallback | `src/prompt-mode.ts:21-28` |
| 切档 = 注销旧 section + 注册新 section；卸载时 `set('off')` 防泄漏 | `src/prompt-control.ts:155-183`、`src/index.ts:151-154` |
| 持久化到宿主 settings，写失败只告警不阻塞 UI | `src/prompt-control.ts:129-147` |
| 控制端点 GET/POST，同源、`readJsonObject` 256 字节上限、非法 mode 返回 400 | `src/prompt-control.ts:190-233`、`src/prompt-control-url.ts` |
| 开关 UI 挂在输入框工具行星形菜单，可悬停看每档说明 | `src/client/index.ts:28-33`、`README.zh-CN.md:160` |

**对 R1 的修正**：R1 把开关设计成布尔 `genuiEnabled`（`GenUISwitch.vue` 的 `defineModel<boolean>`），容易出现「关掉开关后历史卡片怎么办」的歧义。正确语义是 **prompt 注入开关 ≠ 渲染开关**，渲染器应常驻。四档是增强项，是否采纳由闸口决定；「关掉仍渲染历史卡片」这条语义建议无条件吸收。

### 4.7 懒加载、降级、主题、样式桥接

| 机制 | 位置 | 要点 |
|---|---|---|
| runtime 懒加载 | `src/client/load-genui-runtime.ts:14-38` | `customElements.get()` 已定义即短路；单例 in-flight；`<script type="module">`；load 后二次校验元素确实注册，否则报错 |
| 失败可重试 | 同上 L25-29 | error 时清 `loading`、移除 script；`tests/load-genui-runtime.spec.ts` 有专门用例 |
| 空闲预取 | 同上 L41-49 | `requestIdleCallback` 降级 `setTimeout(0)`；预取失败静默，不阻塞启动 |
| 卡片级降级 | `GenuiVueCard.tsx:62-74` | `loading` → `aria-busy` 占位；`error` → 空 `div[data-dsh-genui-card-error]`，不炸整条消息 |
| 流式 JSON 修复 | `src/client/genui-theme.ts:50-68` | 用 core 的 `repairJson()` + `RepairJsonState.SUCCESS` 决定 `isJsonComplete`；修复失败则把原字符串交回 `GenuiRenderer` 走它自己的错误展示 |
| 暗色主题同步 | `genui-card-element.ts:40-53`、`genui-theme.ts:19-43` | `MutationObserver` 观察 `body[data-ds-dark-theme]`；canvas 图表不继承 CSS 变量，需给 `TinyHuicharts*` 组件单独写 `options.theme = 'cloud-dark'/'cloud-light'` |
| 样式 token 桥接 | `src/client/genui-card-host.css` | 把 tiny-robot 的 `--tr-*` token 映射到卡片 `--content-bg` / `--text-color` 等；因为「DSH hosts the renderer alone」 |
| 构建门禁 | `tests/client-bundle-split.spec.ts` | 断言 thin client 6 个文件**不含** `from 'vue'` / `@opentiny/genui-sdk-*` 值导入（保证隔离不被破坏）；断言 runtime bundle 内 Vue feature flags 已替换 |

### 4.8 一句话总结可移植性

| 可移植（建议吸收） | 宿主强耦合（不搬） |
|---|---|
| `splitAssistantText` 双格式/流式/多块合并 | `@deepseek-ai/cordis` 服务、`dsh.client.inject`、`cordis.patch.yml` |
| `GenuiRenderer` / `GenuiConfigProvider` 官方 subpath + props | React 18 `GenuiAssistantNodeView` / 宿主 Chat Node slot shadowing |
| `ICustomAction` + `genPrompt(customActions)` 闭环 | `window.__ModuleLoader__` 模块表、`tsdown` 构建流水线 |
| `genPrompt` 三档 meta + `adjustAuthoringPrompt` | DSH settings / systemPrompt 服务、profile 路由 |
| 四档开关语义（prompt-only）、懒加载/降级/主题/样式桥 | `/dsh-genui/runtime.js`、`/api/dsh-genui/prompt` 路由 |

---

## 5. 顺带发现的两个 web-admin 侧风险（本轮实测）

1. **Vite alias 的字符串前缀匹配会打断 subpath import。**
   `config/vite.config.base.ts:67-68` 是 `{ find: '@opentiny/genui-sdk-vue', replacement: '.../frameworks/vue/src/index.ts' }`。Rollup/Vite alias 对字符串 `find` 按前缀命中，`@opentiny/genui-sdk-vue/renderer` 会被替换成 `.../src/index.ts/renderer` 而解析失败。若采纳官方 subpath，必须把 L67 改成**精确匹配根入口的正则**，并为 `/renderer`、`/config-provider` 各补一条显式 alias（或让 genui 包走 node_modules、用 resolve 插件按 importer 分流）。
   另外 `vite.config.base.ts:135-138` 的 `optimizeDeps.entries` 注释已明确「app 构建图不引入该树」——三条 genui alias 目前是**空挂**状态，R1 判断成立。

2. **本地 0.5.1 兼容 shim 写了硬编码绝对路径。**
   `src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts` 用 `export * from 'D:/UCT/projects/uctoo/apps/web-admin/node_modules/@opentiny/tiny-robot-kit/dist/index.mjs'` 绕过 alias 递归（目的是 polyfill 0.5.1 已移除的 `STATUS` / `GeneratingStatus`）。该路径换机器即失效，且私有路径不适合进开源快照。它同时说明：**本地已经为 genui 与 0.5.1 共存做过一次适配**，是 R1 方案可复用的现成资产，但需要在阶段 2 决策时一并处理。

---

## 6. 对既有工程文档的影响矩阵

> 以下只列「需要改什么」，**本轮未改主体结论**（保留 R1/R2 可追溯性），修订以各文档追加的 R3 章节承载。

| 文档 / 位置 | R1/R2 结论 | 本轮事实 | 建议处置 |
|---|---|---|---|
| `README.md:20` 核心结论 1 | dsh-genui 只作机制参照、零 `@opentiny` 依赖 | 当前目录已是 Vue/OpenTiny 实现，4 个 `@opentiny` 依赖 | **作废**，改为「前提已更新，见补充研究」 |
| `README.md:23-25` 核心结论 2 | 两轮同步未升级、只能源码切片 | 源码树滞后但 **npm 1.4.0 已发布**；官方 subpath 可用 | **修订**，区分「源码树」与「npm 发布线」 |
| `research.md:55-72` §1.2 | 本质区别 / 不可复用 | 同上 | **作废**，保留作历史记录 |
| `research.md:118-147` §四 | 整包接入仍跑不起来、需 npm 装 tiny-schema-renderer | 1.4.0 已闭环；`tiny-schema-renderer` 在 1.4.0 是 **devDep**，运行时是否需装待 POC | **修订** |
| `research.md:250` 附录 B | 「dsh-genui 全仓 `@opentiny` 检索 0 处」 | 对旧 clone 成立，对当前仓库为 4 个 | **标注适用对象** |
| `spec.md:33` 开头前提 | 同上 | 同上 | **作废 + 追加 §8 修订层** |
| `spec.md:39-41` 双阶段口径 | 阶段 2「必须采用 renderer-only 切片」 | 切片可改为官方 subpath import | **保持双阶段，放宽阶段 2 实现手段** |
| `design.md:32,45,46,47` 技术选型表 | 阶段 2 依赖 / 回传协议 | 官方 1.4.0 三包 + `ICustomAction` | **追加 §12 路线 C 供决策** |
| `design.md:129-132` 路线选型 | 路线 D 写的是 `@changfenhuang/dsh-genui` React | 现项目是 Vue renderer + React 宿主 | **修订路线 D 描述** |
| `design.md:146-158` 版本矩阵 | 只比对源码树 | 需补 npm 1.4.0 一列 | **追加** |
| `design.md:192-201` 协议 | 明确「不引入 dsh-ui 标签」 | 当前项目用 ` ```schemaJson `，结论仍成立；但可补 `<schemaJson>` 标签兼容 | **保留 + 补双格式** |
| `design.md:216-219` 回传 | `[genui-action]` 文本协议 | 官方 `ICustomAction` | **建议替换** |
| `design.md:296` 铁律 8 提醒 | 「GenuiRenderer props 本轮未逐行实测」 | 已由 `genui-card-element.ts:60-65` 实测 | **可销项** |
| `design.md:429` POC V1 | `tiny-schema-renderer` 版本契约 | 1.4.0 列为 devDep，可能已内联到 dist | **V1 判据改写** |
| `tasks.md` T-10 / T-13 / T-14 | 回传协议 / 切片 / 官方替换 | 同功能采纳上游实现 | **追加 R3 备选任务，不删原任务** |

---

## 7. 建议：新增「路线 C」，但把决策权留给闸口

**建议内容**（不擅自实施）：阶段 1 保持 R1 设计不动（零新增依赖、确定可跑）；**阶段 2 从「手工 vendor 源码切片」改为「npm 官方 1.4.0 + subpath import」**：

```
npm: @opentiny/genui-sdk-vue@1.4.0
     @opentiny/genui-sdk-core@1.4.0
     @opentiny/genui-sdk-materials-vue-opentiny-vue@1.4.0

import { GenuiRenderer }        from '@opentiny/genui-sdk-vue/renderer'
import { GenuiConfigProvider }  from '@opentiny/genui-sdk-vue/config-provider'
import { genPrompt }            from '@opentiny/genui-sdk-core'
import { materialsMeta, miniMaterialsMeta, plusMaterialsMeta } from '.../meta'
import { plusMaterials }        from '.../materials'
```

配套必须同时解决：① `vite.config.base.ts` L67/72/76 的 alias 前缀匹配问题；② 0.3.3 依赖树与宿主 0.5.1 的解析分流（dsh-genui 用自包含 bundle，web-admin 更轻的做法是 Vite resolve 按 importer 分流）；③ `genPrompt` 必须过 `adjustAuthoringPrompt` 改写；④ prompt 侧声明 `customActions` 与前端 `execute` 同名。

**为什么建议但不直接改**：引入 3 个 npm 依赖会让 0.3.3 依赖树进入 `node_modules`，属于架构级取舍；用户偏好「架构判断在规划期先抛建议再写代码」。以下四点需要用户明确：

| # | 待决策 | 影响 |
|---|---|---|
| D1 | 是否采纳路线 C 作为阶段 2 主推（替换手工切片） | 决定 T-13/T-14 内容与 `vite.config.base.ts` 改造范围 |
| D2 | 是否允许新增 3 个 npm 依赖（含 0.3.3 ×3 与 `@opentiny/vue 3.31`） | 依赖树双版本并存；需评估打包体积与样式冲突 |
| D3 | 开关是否从布尔升级为四档 `off/mini/standard/plus` | 影响 `GenUISwitch.vue`、`REQ-GENUI-01` 验收条件与 UI |
| D4 | 隔离形态：自包含 runtime bundle + custom element，还是 Vite resolve 分流 | web-admin 是 Vite/Vue，前者可能不必要地增加构建复杂度 |

**至少建议无条件吸收的两条**（与架构取舍无关、纯收益）：
- 「开关只控 prompt 注入，渲染器常驻，关掉仍渲染历史卡片」；
- `splitAssistantText` 的双格式兼容、流式未闭合、单轮多块合并数组。

---

## 8. 诚实标注：本轮没有验证的部分

1. **未在 web-admin 里实际安装 / 编译 / 打开浏览器**。本轮结论基于 dsh-genui 源码、其 `pnpm-lock.yaml`、npm registry packument、web-admin 本地配置三方的静态核对。用户全局约定「编译 / 浏览器实测由人工在独立 cmd 执行」，AI 不跑前端 build。
2. `tiny-schema-renderer@1.0.0-beta.6` 在 npm 1.4.0 中是 **devDependency**；其 `RENDERER_SETTINGS_KEY` 是否已内联进 `dist/renderer.js`、运行时是否仍需独立安装，**未验证**，必须由 T-01 POC 判定。
3. `@opentiny/vue ~3.31.0`（genui 1.4.0）与 web-admin `^3.32.0` 同图并存是否有组件/样式冲突，未验证。
4. 官方 `genPrompt` 产出的 schema 与本地 `GENUI_CONFIG` / `handleSchema.ts` 的 low-code 契约（`{componentName:'Page', state, children}` + `JSExpression`）是否完全一致，未验证。
5. 自定义元素 + light DOM 隔离在**纯 Vue 宿主**里是否必要，未验证；R1 的 Vite alias 分流可能足够。
6. `dsh-genui` 的 `lib/genui-runtime.js` 产物本轮未做体积/内容分析（仓库 checkout 未执行 build），仅读构建配置与测试断言。

---

## 附录：本轮可回放的核查清单

| 核查 | 结果摘要 |
|---|---|
| `git remote -v` / `git log --oneline -3` | `github.com/lhuans/dsh-genui.git` / `e97733f` |
| `cat package.json` | `dsh-genui@0.3.1`；4 个 `@opentiny` devDeps（含 1.4.0 三件 + `tiny-schema-renderer 1.0.0-beta.6`） |
| `grep -A40 '@opentiny/genui-sdk-vue@1.4.0' pnpm-lock.yaml` | L4381-4397：仍 `tiny-robot 0.3.3`×3、`@opentiny/vue 3.31.0` |
| `registry.npmjs.org/@opentiny/genui-sdk-vue/1.4.0` | exports 含 `./renderer`、`./config-provider`；`tiny-schema-renderer` 为 devDep；`unpackedSize 18132881` |
| `.../genui-sdk-materials-vue-opentiny-vue/1.4.0` | exports 含 `./meta`、`./materials`；`unpackedSize 283593`；无 tiny-robot |
| `.../genui-sdk-core/1.4.0` | 仅根导出；`unpackedSize 175906`；依赖 `jsonrepair` 等 |
| `cat src/client/genui-card-element.ts` | 官方 subpath import、`GenuiRenderer` props、`defineCustomElement(..., {shadowRoot:false})` |
| `cat src/client/split-assistant-text.ts` | 双格式 / 流式未闭合 / 多块合并数组 |
| `cat src/index.ts` | `genPrompt('Vue', meta, CONTINUE_CHAT)`、三档 meta、runtime 路由注册 |
| `cat src/authoring-prompt.ts` | 4 条最高优先级句子改写 |
| `cat config/vite.config.base.ts` L55-150 | 三条 genui alias 空挂、字符串 find 前缀匹配、`optimizeDeps.entries` 注释 |
| `find src/lib/genui-sdk/packages -name dist` | **无任何 dist 目录** |
| `cat src/lib/.../tiny-robot-kit-shim.ts` | 硬编码绝对路径 + `STATUS`/`GeneratingStatus` polyfill |
| `grep -n '1\.4\.0' log/opentiny-update.md` | L28-39 一批 `@opentiny/genui-sdk-*@1.4.0-feature-github-action-test.*` tag |
