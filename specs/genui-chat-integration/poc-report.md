# GenUI 1.4.0 POC 冒烟报告（T-01 / T-17 判据回填）

## 文档信息

| 项 | 值 |
|---|---|
| 工程 | `genui-chat-integration` |
| 阶段 | code 步 R13（genui6 复测通过，V1' = `pass`；阶段 2 准入放行） |
| 日期 | 2026-11-06 |
| 状态 | **POC 冒烟通过**：V1' / V2' / V4' 通过，V3' 截图初判通过；V5' 主应用回归与 `vue-tsc` 待人工执行；**闸口已放行 T-19~T-21 代码编写**。**R14 注记**：四档开关与 `baseURL` 已接线 ⇒ **V6' 现在可测**（切档后请求地址应始终不变），本文「暂不可测 / 待 T-19」均为 R13 时点记录 |
| 权威手册 | `final-decision.md` §7 步骤 6（判据定义）、§7 R11（首轮复核）、§7 R12（根因与纠正）、**§7 R13（本轮回执与 T-21 契约实测）** |
| 证据文件 | `apps/web-admin/log/genui1.png` ~ `genui6.png`（06:21 / 06:24 / 06:25 / 06:28 / 06:54 / 07:32） |

## 被测对象

- 入口：`http://localhost:3031/poc-genui.html`（dev server 已在 3031；改 `vite.config.*` 后 Vite 会自动重启）
- 依赖：`@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0`（精确锁）
- 官方 subpath：`/renderer`、`/config-provider`、materials `/materials`
- 宿主：Vite 6.4.4 / Vue 3.5 / tiny-robot 0.5.1 / `@opentiny/vue ^3.32.0`
- POC 页刻意不引入主应用 router / pinia / seed / API 拦截 / UnoCSS
- AI 侧未跑浏览器；本报告为**用户截图转录 + 官方产物源码/运行时实测**的复核结论

> **⚠️ R11 结论更正**：R11 曾判定「三处 `fail` 均非集成失败、V1' 未被测到、Page 是负向对照」。其中「V1' 未被测到」只对 genui1~3 成立；**`genui4` / `genui5` 是有效组合下的真实 fail**，「Page 是负向对照」与「`Page/state/children` 契约担忧下调」两条均被官方 `genPrompt` 原文推翻。详见「R12 根因」小节。

## 首轮截图逐图转录（genui1~3，R11）

| 图 | 控制区组合 | 自检面板关键原文 | 其他可见信息 |
|---|---|---|---|
| genui1 | `standard` / 单组件根 / **流式未闭合已勾选** | `V1' fail — 容器已挂载；文本=""；子节点=1` | `Vue 3.5.43；捕获告警 0 条`；`档位 standard，注入组件 54 个`；控制台捕获 `暂无`；action 日志成对 `ping params={"from":"poc-button"} contextKeys=source` / `返回值="pong"` |
| genui2 | `standard` / **Page 容器** / **流式未闭合已勾选** | 同上 | `档位 standard，注入组件 54 个`；当前 content 为 `{"componentName":"Page","children":[{"componentName":"TinyButto...` |
| genui3 | **`off`（不渲染）** / 单组件根 / 完整 JSON | `V1' fail — 未找到 .schema-render-container` | 渲染区 `off：本页演示，渲染器不挂载。正式开关语义是 prompt-only…`；`档位 off，注入组件 54 个`；content 为完整单组件根 JSON |

这三张**确实**都不满足 V1' 成立条件，R11 的 `skip` 语义修正对它们有效。

## 第二轮截图转录（genui4 / genui5，R12）

| 图 | 组合 | V1' 原文 | 判定 |
|---|---|---|---|
| genui4（06:28，旧版 POC） | `mini` / 单组件根（meta snippets）/ 完整 JSON / 流式未勾选 | `fail — 容器已挂载；文本=""；子节点=1` | **有效组合，真 fail**；`档位 mini，注入组件 54 个`、`Vue 3.5.43` / 0 告警、多组 ping/pong |
| genui5（06:54，R11 判据页已生效） | `standard` / 单组件根（官方 meta snippets，V1' 正式判据）/ 完整 JSON / 流式未勾选；组合条**绿色**「V1' 有效判定条件成立」 | `fail — 容器已挂载；文本=""；子节点=1；DOM="<div data-v-4cf1cd88="" class="loading-warp"><div ... class="loading"><span ...>` | **有效组合，真 fail，DOM 给出决定性线索** |

genui5 同时确认 R11 判据页改动全部生效（新下拉文案、绿色组合条、「流式未闭合不白屏」行 `idle — 未勾选，本项不适用`、物料 54 个、Vue 3.5.43 / 0 告警、ping/pong 正常、content 完整）。**mini 与 standard 两档独立复现，排除档位因素。**

## 第三轮截图转录（genui6，R13）—— V1' = `pass`

`genui6.png`（07:32，83 KB），用户附言「看起来正确了」：

| 项 | 原文 |
|---|---|
| URL / 控制区 | `localhost:3031/poc-genui.html`；`standard` / `Page 根 + children（genPrompt 强制契约，V1' 正式判据）` / 流式未闭合**未勾选** |
| 组合提示条 | 绿色 `当前组合：standard / Page 根（正式） / 完整 JSON — V1' 有效判定条件成立，请看下方结果` |
| **渲染区** | **黑色 primary 按钮 `GenUI 1.4.0 POC 卡片`** |
| **V1'** | **`pass — 容器已挂载；文本="GenUI 1.4.0 POC 卡片"；子节点=1；DOM="<div data-v-68c3e02f="" data-tag="div" … text="GenUI 1.4.0 POC 卡片" type="primary" …><button class="tiny-button tiny-button--primary" aria-disabled="false" …>`** |
| V2' / V3' / V4' | `Vue 3.5.43；捕获告警 0 条`；黑色按钮未污染本页控件；控制台捕获 `（暂无）` |
| 物料 / 流式 / action | `档位 standard，注入组件 54 个`；`idle — 未勾选「流式未闭合」，本项不适用`；action 日志 `（暂无）`（本图未点按钮） |
| 当前 content | `{"componentName":"Page","state":{},"methods":{},"children":[{"componentName":"TinyButton","props":{"text":"GenUI 1.4.0 POC 卡片","type":"primary"}}]}` |

**决定性差异**：R12 的 `DOM=` 是 `<div class="loading-warp">`，R13 是真实 `<button class="tiny-button tiny-button--primary">` ⇒ R12 的 `Page` 根契约修复在真实浏览器生效，路线 F 可用。

## V1'~V6' 判据回填表

| 判据 | 期望 | 实测结果 | 证据 | 判定 |
|---|---|---|---|---|
| V1' | 官方 subpath 能解析并渲染出一张卡片；`tiny-schema-renderer` 无需独立安装 | **出卡片通过**：渲染区黑色 primary 按钮 `GenUI 1.4.0 POC 卡片`，DOM 为真实 `<button class="tiny-button--primary">` | genui6 `pass` + DOM 片段 | **通过**（R13） |
| V2' | 控制台无 Vue 重复实例告警 | `Vue 3.5.43；捕获告警 0 条`，控制台捕获 `（暂无）` | 六图一致 | **通过** |
| V3' | `@opentiny/vue 3.31` 与 `^3.32` 同图时样式不串 | 黑色按钮仅出现在渲染区，本页下拉 / 复选框 / 白色按钮未受影响 | genui6 | **截图初判通过**（人工比对项，建议确认） |
| V4' | 0.3.3 与 0.5.1 运行时不争抢全局单例 | POC 作用域内 0 报错、无白屏；`ThemeProvider` 正常加载 | 六图控制台 | **POC 内通过**；完整结论待 V5' |
| V5' | 回主应用 `/` 无回归 | 六张截图均在 `/poc-genui.html` | — | **未做**（待人工） |
| V6' | 四档开关后 `streamText.baseURL` 不变 | **暂不可测**：四档开关与 `streamText` 接线属 T-19 | — | **不适用（本阶段）** |

## 附加冒烟

| 项 | 期望 | 实测 |
|---|---|---|
| 物料档位 | 三套官方物料都能出卡片，`off` 不挂载 | **`standard` 已出卡片（genui6）**；`mini` 注入 54 个组件但当时 schema 写错未出卡片、`off` 按 `v-if` 不挂载（genui3）；**`plus` 与 `mini` 修复后出卡片仍待补截图** |
| schema 形态 | 至少一种出卡片 | **`Page` 根 + `state/methods` + 顶层 `children` 已出卡片（genui6）**；单组件根停在 `.loading-warp`（genui4/5），负向对照成立 |
| 流式未闭合 | 截断 JSON 不白屏、不抛未捕获异常 | **符合预期**：genui1/2 空白、0 告警；`repairJson(截断)` → `repaired-parse`，`DeltaPatcher` 对 `Page` 根截断串输出 `children: []` ⇒ 按设计停在 loading。修复后未复测流式组合 |
| `ICustomAction` 手动回传 | 日志出现 `ping params=...` 与 `返回值=pong` | **通过**：genui1~5 均出现成对 `ping params={"from":"poc-button"} contextKeys=source` / `返回值="pong"`；genui6 未点按钮，不构成回归 |
| 切换档位 / 流式 / schema | 每次切换后自检重新判定 | V1' 文案随 `off` / 流式 / schema 切换变化；genui5/6 显示 R11/R12 判据改动均生效；**残留 DOM 未专门验证** |

## V1' 根因与运行时实测（R12，非推测）

`dist/injection-tokens-DDgspg4x.js` 中 `CS`（`SchemaRenderer`，renderer 以 `import { l as D }` 引用）：

```js
// setup: const _ = reactive({});  U(schema) 里 Object.assign(_, M) 浅拷贝顶层字段
render() {
  const n = { componentName: "div", props: this.pageSchema.props || {}, children: this.pageSchema.children };
  return this.pageSchema.children?.length ? xo(Rw, { schema: n, parent: this.pageSchema }) : [xo(x_)];
}
```

`x_` = `class="loading-warp"` 占位组件（同文件 `:128500`，`data-v-4cf1cd88`，与 genui5 的 DOM 完全对上）；`GenuiRenderer` 注入的 CSS 又把 `.loading-warp` 设为 `display:none` ⇒ **视觉全空白、控制台零报错**。旧的 `SINGLE_SCHEMA` 没有顶层 `children` ⇒ 永远走 loading 分支，顶层 `componentName` 在这个 render 里根本没被读取。

Node 复刻该分支：

| schema | `pageSchema.children` | `render()` 分支 |
|---|---|---|
| 新：`Page` 根 + `children:[TinyButton]` | `[{componentName:"TinyButton",props:{text,type}}]` | `xo(Rw)` 递归渲染 children |
| 旧：单组件根 | `undefined` | `[xo(x_)]` 只输出 `.loading-warp` |

`DeltaPatcher` 对完整 `Page` 根实测 `success-parse` + 完整 children；对 45% 截断串输出 `children: []`（流式语义不受影响）。

## 官方 schema 契约（推翻 R11 两处误判）

`genui-sdk-core/dist/index.js` 的 `genPrompt` 规则**原文**：

> `- schemaJson 必须是一个根节点 \`componentName\` 为 \`Page\` 的 JSON`
> `- \`state\` 和 \`methods\` 字段必须紧跟 \`"componentName": "Page",\` 之后，请务必先生成 \`state\` 和 \`methods\` 字段，再使用。`
> `- \`children\` 不能放到 \`props\` 里，必须是数组或字符串`
> `- \`children\` 不支持 \`JSExpression\` 表达式；请使用 \`Text\` 组件展示文本`

配套：`ql()` 内置映射 `zl = { Text, div, Slot, Template, Img, CanvasRow, ... }` 含 `Text` / `div`；materials 的 `y` 映射（54 个 `TinyXxx`）供子节点解析。**`Page` 不是物料组件，是根节点约定名**，渲染器内部把它包成 `componentName:"div"` 的虚拟根 —— 所以「materials 里找不到 Page」是正常的，不能反推「Page 形态无效」。

| R11 结论 | R12 正确结论 |
|---|---|
| 官方物料无 Page ⇒ Page 是错误兜底结构、负向对照 | `Page` 是 `genPrompt` **强制根节点名** |
| §8 第 4 条「Page/state/children 契约担忧」下调 | 该担忧**完全成立且已实测命中** |
| `meta.js` snippet 与单组件根同构 ⇒ 格式没写错 | snippet 是物料编辑器片段，**不是**顶层 `content` 契约 |
| 三图都没测到 V1' ⇒ fail 皆非集成问题 | 对 genui1~3 成立；genui4/5 是有效组合真 fail，已定位修复 |

另记**非阻断发现**：materials 产物 `import "@opentiny/vue-theme/theme-tool"` 无扩展名，Node 原生 ESM 报 `ERR_MODULE_NOT_FOUND`，Vite 的 `resolve.extensions` 能补全（页面正常 + 54 组件即证），不要为此改 alias 或补依赖。

## 判据页修正（代码改动）

`apps/web-admin/src/poc-genui/PocGenui.vue`，**未碰主应用 / `vite.config.*` / 依赖**：

- **R11**：`skip` 语义（off / 流式 / 负向对照不打 fail）、组合提示条、「流式未闭合不白屏」独立判据、fail 附 `DOM=` 前 200 字符。
- **R12**：`schemaMode` 默认改 `'page'`；`PAGE_SCHEMA` 补 `state: {}` / `methods: {}` 并紧跟 `componentName: 'Page'`；`Page 根 + children` 升为 V1' 正式判据、单组件根降负向对照；`v1SkipReason` 反转；fail 时区分 `【停在 loading 占位：顶层 schema 缺非空 children】` 与 `【未出卡片：检查组件名 / props】`；下拉、组合条、顶部依据注释、判据引用（改指 §7 R12）同步。

静态校验：`@vue/compiler-sfc` parse / compileScript / compileTemplate / compileStyle 错误数均 0（**不等于** `vue-tsc` 类型检查通过）。

## 阶段 2 准入结论（R13 更新）

- [x] V1'~V4' 全部通过（V3' 为截图初判、人工项待确认）⇒ **阶段 2 准入放行，T-19~T-21 代码编写解禁**。
- [x] V4' 未出现运行时单例争抢 ⇒ 暂不启用 importer 分流 / CSS layer 升级通道。
- [x] 「V1' 失败 ⇒ 停在阶段 1 路线 C」⇒ **不适用**：R12 已论证是 POC 喂错 schema 的用例缺陷；R13 由浏览器确认路线 F 可用。
- [x] 结论回写 `final-decision.md` §7 R13 / §8 / §9、`README.md`、`tasks.md` R4.5、工作日志与本文；R11 误判的更正注记保留备查。
- [ ] **仍待人工**：V5' 主应用 `/` 回归、`vue-tsc --noEmit`、build、`mini`/`plus`/`off`/流式/负向对照补截图。
- [ ] **仍待决策**：T-21「多块合并为 JSON 数组」与官方契约冲突（见下），A/B/C 方案未拍板。

## T-21 契约实测（R13 新增，影响后续设计）

用官方 `repairJson` + `DeltaPatcher` 实测五种输入：

| 输入 | `repairJson` | `pageSchema.children` | 渲染器结果 |
|---|---|---|---|
| 单个 `Page` 根 | `success-parse` | `[TinyButton]` | 出卡片 |
| **顶层数组** `[Page, Page]` | `success-parse`（值本身是数组） | **`null`** | **停在 `.loading-warp`** |
| `Page` 根 + `children:[Page, Page]` | `success-parse` | `[Page, Page]` | 子节点是 `Page` 对象，内置映射只认 `Text`/`div`，未实测 |
| 裸 `<schemaJson>{…}</schemaJson>` | `repaired-parse` + `[DeltaPatcher]: unexpected root level changes` | `null` | 内容被截成 `<schemaJson` |
| 45% 截断 JSON | `repaired-parse` | `[]` | 按设计 loading |

⇒ T-21 验收中「同轮连续多块合并为 JSON 数组挂单卡片」若按字面实现会让卡片消失，与 R12 同一个坑。三方案与推荐见 `final-decision.md` §7 R13.4。**`<schemaJson>` 标签必须在本层剥掉**已据此实现。

## 最小复测清单（R13 更新，下一步）

1. ~~刷新 POC 页复测 V1'~~ ⇒ **已完成**：`genui6.png` 出卡片、`pass`（见「第三轮截图转录」）。
2. **拍板** `final-decision.md` §7 R13.4 的多块合并方案（A/B/C），AI 据此补完 T-21 第三条。
3. 回主应用 `/` 确认 V5'；执行 `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit` 并回传日志 —— 本轮改了 `handleSchema.ts` 的 `ExtractedBlock` 类型，需确认无回归。build 等 T-19~T-21 接线后再跑（已知耗时 15m41s）。
4. 可选补截图：切 `mini` / `plus` / `off`、勾流式未闭合、切「单组件根（负向对照）」确认 V1' 变 `skip`。
5. 确认 T-19 主链路接线口径（四档开关 / `finallyBaseURL` / prompt 接入层 / action 通道）后，AI 从 T-19 / T-20 继续。

## 回填说明

1. 结果必须是实测值或控制台原文，不要写「应该没问题」。
2. 失败时写清失败环节（依赖 / 解析 / 渲染）与依据，禁止静默跳过。
3. 首次打开 POC 页若触发 `new dependencies optimized` 自动刷新，刷新一次后再判定。
4. `vue-tsc --noEmit` 与 `pnpm --filter ./apps/web-admin build` 日志另附，不写进本表。

## 修订记录

| 日期 | 版本 | 内容 |
|---|---|---|
| 2026-11-06 | R10 | 新建判据回填模板（V1'~V6' 待填） |
| 2026-11-06 | R11 | 回填 genui1~3 逐图转录与销项；定性三处 `fail` 为判据误用；补运行时实测与判据页 `skip` 修正 |
| 2026-11-06 | R12 | **补记 genui4/5 两张有效组合真 fail**；定位根因为顶层 schema 缺 `children` ⇒ `.loading-warp`；以 `genPrompt` 原文推翻 R11 两处误判；POC 默认 schema 改 `Page` 根 + `state/methods/children`；明确「不回退路线 C」的理由与新最小复测清单 |
| 2026-11-06 | R13 | **回填 genui6 复测：`V1' = pass`**（真实 `tiny-button--primary` DOM），V1'~V6' 销项、阶段 2 准入改判「放行」；新增五输入 `repairJson` 契约实测 ⇒ 发现「多块合并为顶层数组」会让卡片消失，三方案待拍板；最小复测清单更新 |
