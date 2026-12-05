# GenUI 集成 — 定稿决策与执行手册（R4）

## 文档信息

| 项 | 值 |
|---|---|
| 工程 | `genui-chat-integration`（web-admin 聊天中实装 GenUI 生成式 UI） |
| 版本 | **2.10 定稿 + code 步 R14**（用户授权按业界最佳实践自主决策；四档开关 / prompt / 多块合并 / 渲染器 / action 接线） |
| 日期 | 2026-11-05 创建 ｜ 最近修订 2026-11-06（R14） |
| 技能 | `apps/agentskills-runtime/skills/sdd` |
| 状态 | **闸口已确认；POC V1' = `pass`、阶段 2 准入放行；code 步 T-19 / T-20 / T-21 实现代码已全部落盘且自检通过，test 步待人工全量验证（全量 `vue-tsc` / build / 浏览器 V5'+V6' / 真实 LLM 出卡 / git 提交）** |
| 上游依据 | 用户 R4 指令（D1~D4 拍板 + 无条件吸收 + 版本标识同步 + 硬编码清理） |
| 权威范围 | **本文是 R4 决策的唯一权威源**；`spec.md` §9、`design.md` §13、`tasks.md` R4、`research.md` 附录 D 均为指向本文的生效层 |
| R5 修订 | 2026-11-05：§7 人工 cmd 命令由 npm 改为**上层 monorepo 根目录的 pnpm 格式**（两仓根配置一致、命令通用）；仅改命令口径，D1~D4 决策与已完成的代码改动均不变 |
| R6 修订 | 2026-11-05：人工执行步骤 1 报 `ERR_PNPM_PUBLIC_HOIST_PATTERN_DIFF`；§7 新增「步骤 0.5」根因诊断与会话级处置（零重建、不改任何 .npmrc），步骤 1 命令改为单行 + `set npm_config_shamefully_hoist=true` |
| R7 修订 | 2026-11-05：人工 `pnpm add` 日志（`log/pnpminstall.txt`）复核通过；§7 追加「步骤 1 实测复核」——三方交叉证据、`./renderer` 产物级销项、警告定性、步骤 2~6 待执行 |
| R8 修订 | 2026-11-06：人工回传步骤 2/3 日志；步骤 2 依赖树判据确认通过，步骤 3 `git diff --check` 被 Git 分页器 `less` 卡住（18 处 `(END)` + less/git 进程存活）；§7 步骤 3 命令改为 `--no-pager` + 限定路径，新增「步骤 2/3 实测复核与分页器脱困」专节 |
| R9 修订 | 2026-11-06：人工回传「步骤 4~6 正常执行完成，无报错和异常，web 应用启动运行正确」；§7 新增「步骤 4/5/6 人工验证回执与状态销项」专节（只读痕迹、销项表、**build/dev 通过 ≠ GenUI 接通**边界、下一步），§8 / §9 状态同步 |
| R10 修订 | 2026-11-06：用户更新日志并放行 code 步；§7 新增 R10 专节——**执行顺序修订（T-18 最小接线必须先于 T-17）**、R9 证据补正、代码改动清单、官方 materials 三档实测、人工 POC 验证步骤；新增 `poc-report.md` 判据回填模板 |
| R11 修订 | 2026-11-06：人工回传 3 张 POC 截图；§7 新增 R11 专节——**首轮 `fail` 定性为判据设计缺陷而非集成失败**、三图逐图复核、`repairJson`/`DeltaPatcher` 运行时实测、官方物料无 `Page` 的事实、POC 判据页 `skip` 修正与最小复测步骤；`poc-report.md` 回填首轮证据（**R11.3 的两条结论已被 R12 推翻，见 §7 R12.1**） |
| R12 修订 | 2026-11-06：人工回传 `genui5.png`（并补发现 `genui4.png`）；§7 新增 R12 专节——**有效组合下 V1' 确为 fail，根因 = 顶层 schema 缺非空 `children` ⇒ 只渲染 `.loading-warp`**；`genPrompt` 强制 `Page` 根契约实测、**推翻 R11「Page 是负向对照 / 契约担忧下调」两处误判**、POC 默认 schema 改为 `Page + state/methods + children`、loading 分支独立诊断、最小复测步骤 |
| R13 修订 | 2026-11-06：人工回传 `genui6.png`「看起来正确了」；§7 新增 R13 专节——**V1' = `pass` 逐字复核与销项、阶段 2 准入放行**、`repairJson`/`DeltaPatcher` 五输入实测**发现 T-21「多块合并成顶层数组」与官方渲染器契约冲突**并出 A/B/C 三方案待拍板、T-21 前两条（`<schemaJson>` 标签剥离 + `complete=false`）落盘与 8 组自检；§8 / §9 同步 |
| R14 修订 | 2026-11-06：用户回执「1）选 A 2）3）4）都看不懂，请你按业界最佳实践决策」⇒ 多块合并定方案 A，其余四条接线口径由 AI 一次性拍板并直接实现，不再回问；§7 新增 R14 专节（7 条决策 + 依据 + 对用户的影响）、落盘 T-19 / T-20 / T-21 实现代码与自检、§8 风险销项与 §9 闸口同步；**R14 收尾**：状态行由「实施中」改为「实现完成、test 步待人工全量验证」 |

> **层次说明**：R1/R2 是初版四阶段文档；R3 是「重新 clone 正确 dsh-genui」后的补充研究与**建议层**（待拍板）；**R4 是用户拍板后的定稿层**。冲突时以本文为准，R1~R3 原文保留备查、不重写。

---

## 1. 决策回执

| # | 事项 | 用户指令 | 定稿结论 | 生效状态 |
|---|---|---|---|---|
| D1 | 阶段 2 是否采纳官方 | 采纳 | **采纳路线 F**：npm `@opentiny/genui-sdk-*@1.4.0` + 官方 subpath import，替换 R1 的「路线 B 手工源码切片」。（R3 §12.3 曾把它叫「路线 C」，与 `design.md` §3.1 阶段 1 的「路线 C 纯 Vue 轻量渲染器」撞名；R4 统一改名为**路线 F**） | 已生效（design §13） |
| D2 | 是否允许新增 3 个 npm 依赖 | 允许 | **允许**：`genui-sdk-vue` / `genui-sdk-core` / `genui-sdk-materials-vue-opentiny-vue`，均 `@1.4.0` 精确锁 | 已生效（人工安装，见 §7） |
| D3 | 开关是否升四档 | 确认升 | **四档** `off / mini / standard / plus`；兼容旧布尔持久化 | 已生效（spec §9） |
| D4 | 隔离形态选哪个 | 「看不懂，对标业界最佳实践自行评估」 | **方案 B：Vite resolve 精确分流 + 同图集成**；不采用自包含 runtime bundle + custom element | 已生效，评估全文见 §2 |
| — | 无条件吸收：开关语义 | 采纳 | **prompt-only / 渲染常驻**：开关只控 prompt 注入，关闭后历史卡片仍渲染 | 已生效（spec §9.1） |
| — | 无条件吸收：解析层三特性 | 采纳 | **双格式**（` ```schemaJson ` + `<schemaJson>`）、**流式未闭合围栏**、**同轮多块合并为数组挂单卡片** | 已生效（spec §9.2） |
| — | 版本标识同步 | 「落后于上游则同步」 | 本地 10 个 genui-sdk 子包 `version` 同步到 npm 发布线 **1.4.0** | **已执行**，见 §3 |
| — | 硬编码优化 | 「本地代码有硬编码的都应该优化掉」 | 运行态绝对路径清零；生成物/历史文档按类处置 | **已执行**，见 §4 |

---

## 2. D4 独立评估：隔离形态怎么选

### 2.1 先把两个方案说成人话

| | 方案 A：自包含 runtime bundle + 自定义元素 | 方案 B：Vite resolve 精确分流 + 同图集成 |
|---|---|---|
| 大白话 | **另盖一间房**：把 Vue、GenUI SDK、它自己那套旧版依赖整包打成一个独立 JS 文件，页面上用一个 `<genui-card>` 标签把这间房挂进来。房里家具自带，跟主屋互不干扰 | **同一套房里分抽屉**：不另盖房，GenUI 就是普通 npm 包装进现有工程；它要的旧版依赖由 npm 放在它自己的 `node_modules` 抽屉里，主应用继续用新版本；把构建配置里的路径匹配改精确，不要串味 |
| 典型代表 | dsh-genui 的做法（custom element + 动态 import URL + light DOM） | Vite / Rollup 单应用的标准做法 |

### 2.2 为什么 dsh-genui 必须选 A，而 web-admin 不该照抄

`dsh-genui@0.3.1` 的**宿主是 React 18 + DSH Cordis 插件框架**：Vue 组件没法直接在 React 树里渲染，插件还以「Node 侧暴露 URL、浏览器按需加载」的方式分发资源。自包含 bundle + 自定义元素是它为**跨框架宿主**付的成本，不是 GenUI 本身的要求。

web-admin 的实测情况完全不同：

1. **同栈、单构建**：web-admin 是 Vue 3.5 + Vite 6 单仓单构建；`@opentiny/genui-sdk-vue@1.4.0` 声明 `vue: ^3.5.13`，同样是 Vue 3.5。**没有跨框架边界**，也就没有 A 存在的理由。
2. **冲突的性质是「依赖树里两个版本」，不是「两套运行时」**：1.4.0 仍钉死 tiny-robot `0.3.3`×3 / `@opentiny/vue ~3.31.0`，宿主是 `0.5.1` / `^3.32.0`。npm 的嵌套依赖天然允许多版本共存；业界对这类问题的标准解法是**精确 alias + `resolve.dedupe` 保证 Vue 单实例**，而不是把应用拆成微前端。
3. **微前端式隔离的适用判据是「跨框架 / 独立部署 / 多团队并行发布」**，web-admin 三条都不满足。提前引入等于白付成本：重复打包 Vue、额外构建产物与分发链路、跨边界事件/状态序列化、light DOM 下 TinyVue 弹层与 teleport 依赖全局样式、主题 token 需桥接（`--tr-*` → `--content-bg`）、HMR 与调试链路变长、canvas 图表还得单独处理暗色主题。
4. **Vite 官方工具箱就够用**（`vite.dev/config/shared-options`，本轮已核对原文）：
   - `resolve.alias` 的类型是 `Array<{ find: string | RegExp, replacement: string }>`，`find` **支持正则**；
   - 「The order of the entries is important, in that the first defined rules are applied first」——精确规则放前面即可避免前缀误伤；
   - 「When aliasing to file system paths, always use absolute paths」——这里说的是 `replacement` 必须用绝对路径，正确写法是 `resolve(__dirname, ...)`，**不是**写死盘符（正好呼应 §4 的硬编码清理）；
   - `resolve.dedupe` 用于「force Vite to always resolve listed dependencies to the same copy」，专门处理 monorepo / 提升导致的重复副本。

> 现有 `config/vite.config.base.ts:67` 的 `find: '@opentiny/genui-sdk-vue'` 是**字符串**，Rollup/Vite alias 按前缀命中，官方 subpath `@opentiny/genui-sdk-vue/renderer` 会被拼成 `.../src/index.ts/renderer` 而解析失败。这正是方案 B 要修的那一处，不是方案 B 的缺陷。

### 2.3 结论（我替你拍板）

> **采用方案 B：同图集成 + Vite resolve 精确分流。不采用自包含 runtime bundle / custom element。**

理由一句话：**web-admin 和 GenUI 是同一套 Vue/Vite 栈、同一个构建图，唯一的差异只是依赖树里两个 tiny-robot 版本；用 npm 嵌套依赖 + 精确 alias 就能解决，不必为「跨框架隔离」这层不存在的约束付整套成本。**

**保留升级通道（不把话说死）**：仅当 T-17 POC 出现**运行时**冲突（不是解析冲突），例如 0.3.3 与 0.5.1 在同一模块图里争抢全局单例、`@opentiny/vue 3.31` 与 `^3.32` 的全局 CSS 互相污染且 CSS layer 也隔离不开，才把 GenUI 卡片子树升级为「异步懒加载 chunk + 自定义元素局部隔离」。这是「先简单、必要时再加隔离」，不是一开始就承担全套成本；升级判据写进 §7 步骤 6 的 V4'/V5'。

### 2.4 方案 B 的具体接线（落到 T-18）

1. `config/vite.config.base.ts` L67 / L72 / L76 三条 genui alias 的 `find` 由字符串改为精确正则：`/^@opentiny\/genui-sdk-vue$/` 等；顺序放在 `@opentiny/tiny-robot` 之前。
2. D1 生效后，vendored `src/lib/genui-sdk` **不再进运行时模块图**：删除或停用这三条指向 vendored 源码的 alias，让 npm 1.4.0 包按自身 `exports` 解析（快照降级为参考与补丁来源）。
3. L82 `@opentiny/tiny-robot-kit` 的 alias 保留（0.5.1 shim 仍需要），但同样改精确正则，避免把 `@opentiny/tiny-robot-kit/dist/index.mjs` 误拼；shim 内的相对路径引用不动。
4. 补 `resolve.dedupe: ['vue', '@vue/shared', '@opentiny/vue']` 防止重复 Vue 实例（具体清单按 POC 微调）。
5. 若 POC 发现 genui 包内部 `import '@opentiny/tiny-robot*'` 被本地 0.5.1 alias 劫持，补一个**按 importer 分流**的 resolve 插件：importer 位于 `node_modules/@opentiny/genui-sdk-*` 时放行到该包自带的 0.3.3，其余走本地 alias。这是方案 B 的兜底，不是方案 A。
6. `optimizeDeps` 按需把新包加入 `include` / `exclude`；L127-140「`entries` 固定为 `index.html`」的既有防扫描污染规则**保持不动**。

---

## 3. 版本标识同步（已执行）

### 3.1 先把「上游」分清楚

用户指令是「本地源码的版本标识如果落后于上游版本标识，则将本地的标识和上游同步」。这里有两个「上游」，必须分开看：

| 上游 | 实测结果 | 是否落后 |
|---|---|---|
| 上游 **git 源码树** `D:\UCT\products\gitcode\opentiny\genui-sdk` HEAD | 本地 vendored 与其 **12 个子包 `version` 逐字一致**（`1.0.0` / `0.0.1` / `0.0.0`） | **否**，无需同步 |
| 上游 **npm 发布线** `registry.npmjs.org` 的 `latest` | 10 个包已发布 **1.4.0**，本地仍写 `1.0.0` / `0.0.1` / `0.0.0` | **是** → 本次同步的就是这一条 |

R3 已查明：源码树 `version` 滞后于发布线；`log/opentiny-update.md:28-39` 的 `@opentiny/genui-sdk-*@1.4.0-*` tag 与 `dsh-genui/pnpm-lock.yaml`、npm packument 三方互证。本轮又用 `curl` 逐包查 `latest` 复核，结果如下。

### 3.2 逐包实测对照表（12 个）

| 本地快照子包 | 改前 | npm `latest` | 改后 | 说明 |
|---|---|---|---|---|
| `packages/core` | `0.0.1` | `1.4.0` | **1.4.0** | 消费包（D2 三包之一） |
| `packages/frameworks/vue` | `1.0.0` | `1.4.0` | **1.4.0** | 消费包（`/renderer`、`/config-provider`） |
| `packages/materials/vue-opentiny-vue` | `1.0.0` | `1.4.0` | **1.4.0** | 消费包（`/meta`、`/materials`） |
| `packages/frameworks/react` | `1.0.0` | `1.4.0` | **1.4.0** | 非消费面，按同一规则同步 |
| `packages/frameworks/angular` | `0.0.0` | `1.4.0` | **1.4.0** | 同上 |
| `packages/materials/react-antd` | `1.0.0` | `1.4.0` | **1.4.0** | 同上 |
| `packages/materials/vue-element-plus` | `1.0.0` | `1.4.0` | **1.4.0** | 同上 |
| `packages/materials/angular-opentiny-ng` | `0.0.1` | `1.4.0` | **1.4.0** | 同上 |
| `packages/server` | `0.0.1` | `1.4.0` | **1.4.0** | 同上 |
| `packages/skill-generator` | `0.0.1` | `1.4.0` | **1.4.0** | 同上 |
| `packages/benchmarks` | `0.0.1` | **404（无发布）** | `0.0.1`（不动） | 无上游发布版本可对齐 |
| `packages/chat-completions` | `0.0.1` | **404（无发布）** | `0.0.1`（不动） | 同上 |

未改的两类：monorepo 根 `src/lib/genui-sdk/package.json`（`1.0.0`，根包不发布）；`webmcp-sdk` 9 个子包、`tiny-robot` 7 个子包（本轮逐一比对上游 git HEAD，**版本全部一致，无滞后**）。

### 3.3 诚实声明（必须读）

> **改 `version` 只是标识对齐，不等于把本地源码内容升级到 1.4.0。**
> 本地 `src/lib/genui-sdk` 的代码内容仍对应上游 **git HEAD**；本工程真正运行的是 **npm 正式 1.4.0 包**（D1），D1 生效后 vendored 快照不再进运行时模块图，只作参考与补丁来源。以后判断能力 / API 请以 npm 包为准，**不要以快照的 `version` 字段推断源码新旧**。

影响面已核对，无副作用：
- 全树对 genui-sdk 子包的依赖一律写 `workspace:*`（`docs/`、`benchmarks/`、`frameworks/*`、`materials/*`、`server/`、`skill-generator/` 等），不引用具体版本号 → 改 `version` 不破坏 workspace 协议；
- `config/vite.config.base.ts` 的 genui alias 指向源码文件路径，不读 `version` → 无解析影响；
- `apps/web-admin/package-lock.json`（npm 残留）与**权威的**根 `pnpm-lock.yaml` 均未包含任何 `@opentiny/genui-sdk-*` 条目（web-admin 此前未依赖）→ 本次改 `version` 不触发 lock 不一致；且 `src/lib/genui-sdk/packages/*` 未列入 `pnpm-workspace.yaml`，这些快照不是 workspace 项目。

### 3.4 已改文件（`apps/web-admin/src/lib/genui-sdk/` 下，共 10 个）

```
packages/core/package.json
packages/frameworks/vue/package.json
packages/frameworks/react/package.json
packages/frameworks/angular/package.json
packages/materials/vue-opentiny-vue/package.json
packages/materials/vue-element-plus/package.json
packages/materials/react-antd/package.json
packages/materials/angular-opentiny-ng/package.json
packages/server/package.json
packages/skill-generator/package.json
```

---

## 4. 硬编码清理（已执行）

按「是否影响构建 / 运行」分类处置，不搞无差别批量替换。

| 类别 | 位置 | 处置 | 状态 |
|---|---|---|---|
| **运行态代码（影响构建）** | `src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts:16`：`export * from 'D:/UCT/projects/uctoo/apps/web-admin/node_modules/@opentiny/tiny-robot-kit/dist/index.mjs'` | 改为 **7 层相对路径** `../../../../../../../node_modules/@opentiny/tiny-robot-kit/dist/index.mjs`。相对路径不会被 alias 的 bare specifier 前缀命中，**照样绕过 alias 递归**，但不绑定盘符 / 用户名 / 仓外路径；保留 `@ts-ignore`（指向无类型声明的 `.mjs`）；注释写明 7 层锚点 `shims→src→next-remoter→packages→webmcp-sdk→lib→src→web-admin` | **已改并验证**：`test -f` 通过，`realpath` 解析到 `.../@opentiny+tiny-robot-kit@0.5.1_.../dist/index.mjs` |
| **构建配置注释** | `config/vite.config.base.ts:66` 注释含 `D:/UCT/products` | 去掉仓外私有路径，改为「不再依赖仓外跟踪树」 | **已改** |
| **自动生成物** | `src/lib/webmcp-sdk/packages/next-wxt/.wxt/types/imports.d.ts`（14 处 `D:/UCT/...` 类型引用） | **不手改**：WXT 自动生成、会被重新生成覆盖。已核实 `git ls-files` 计数为 **0**（未被跟踪），且被 `packages/next-wxt/.gitignore:12` 的 `.wxt` 规则忽略 → 换机器在仓库根执行 `pnpm --filter @opentiny/next-wxt exec wxt prepare` 重新生成即可，不进开源快照 | 无需改动（已确认安全） |
| **历史文档 / 素材清单** | `README.md`、`README_en.md`、`SDK_TEST_REPORT.md`、`docs/MOCK_API_FIX.md`、`docs/source-update.md`、`skills/*/SKILL.md`、`src/views/website/assets/video/*.md` 内的 `D:\...` | 属于**内容记录**而非运行态代码，本轮不改，避免大规模无关改动污染 diff；列为后续「文档路径统一相对化」独立事项 | 已登记，不阻塞 |

复核命令与结果：

```bash
grep -rn -E '[A-Za-z]:[\\/]UCT' \
  apps/web-admin/src/lib apps/web-admin/config apps/web-admin/scripts \
  --include='*.ts' --include='*.tsx' --include='*.vue' --include='*.js' \
  --exclude='imports.d.ts'
# → 运行态残留 0 处
```

> 说明：D4 方案 B 的 T-18 会把 alias 全面精确化，届时 shim 可进一步简化为 bare subpath import；本轮先做到「无盘符、无仓外路径、零回归风险」，不提前改动 alias 行为。

---

## 5. 无条件吸收项 —— 正式生效

### 5.1 开关语义：prompt-only / 渲染常驻（REQ-GENUI-01）

- 开关**只控制 prompt 注入**：`off` 时模型按普通对话回答，不注入 GenUI 创作提示词。
- **渲染能力常驻**：无论开关状态，历史消息里的 `schema-card` 一律继续以生成式 UI 呈现，绝不因关闭开关而变回纯文本 / 原始 JSON。
- 依据：`dsh-genui/src/prompt-mode.ts:2-10`、`src/client/prompt-mode-copy.ts:27`；设计落点 `design.md` §3.3，验收写进 `spec.md` §9.1。
- **连带修正 P0 行为**：`CustomAgentModelProvider.ts:160` 现在的 `finallyBaseURL = isGenuiEnabled ? genuiUrl || baseURL : baseURL` 必须去掉——开关一开就把请求打到未配置的 `genuiUrl` 托管服务，是既有 bug，不是特性。

### 5.2 解析层三特性（REQ-GENUI-03 / 04 / 06）

| 特性 | 行为 | 依据 |
|---|---|---|
| 双格式兼容 | 同时识别 ` ```schemaJson ` 围栏与 `<schemaJson>` 标签 | `split-assistant-text.ts:31-36` |
| 流式未闭合围栏 | 流式 / 中断时尾部未闭合围栏也产出片段，`complete=false`，交给渲染器 `isJsonComplete=false`；配合 `repairJson()` 修复，失败则把原文交回渲染器走其错误展示 | `split-assistant-text.ts:101-117`、`GenuiTextBody.tsx:48-57`、`genui-theme.ts:50-68` |
| 同轮多块合并 | 同一轮回复中连续多个 schema 块**合并为 JSON 数组挂单卡片**，不并行挂载多张卡片（上游注释：多卡片并发挂载会触发宿主流式协调崩溃） | `split-assistant-text.ts:75-97` |

落点：`handleSchema.ts`（T-21，已由备选转正式任务）、`GenuiBubbleRenderer.vue` 的 `find` 匹配；验收写进 `spec.md` §9.2。

---

## 6. 定稿后的方案全貌（一页速览）

```
用户打开 GenUI 开关（off / mini / standard / plus，持久化）
        │ 只控 prompt 注入，不改 baseURL
        ▼
Agent 回复携带 ```schemaJson / <schemaJson> 片段
        │ 双格式解析 + 流式未闭合 + 多块合并
        ▼
handleSchema.ts → schema-card 片段（uiContent / artifact 既有字段，不建表不建列）
        │ contentRendererMatches: find(message, content) + renderer + priority
        ▼
GenuiBubbleRenderer.vue（渲染器常驻，关掉开关仍渲染历史卡片）
        │
        ├─ 阶段 1：GenuiLightRenderer.vue（零新增依赖，@opentiny/vue 白名单）→ 确定可跑
        └─ 阶段 2：官方 GenuiRenderer（npm 1.4.0 subpath，D1/D2/D4-B）→ T-17 POC 通过后切换
        │
        ▼
界面交互 → ICustomAction.execute(params, context) → setDraft + submit() 回传会话
```

四档语义（D3）：

| 档位 | prompt 注入 | materials meta（同时是组件白名单） | 兼容旧布尔 |
|---|---|---|---|
| `off` | 不注入 | 不注入（历史卡片仍渲染） | `false` → `off` |
| `mini` | 注入（经 `adjustAuthoringPrompt` 四条改写） | `miniMaterialsMeta`（不含 `TinyTree`） | — |
| `standard` | 同上 | `materialsMeta` | `true` → `standard` |
| `plus` | 同上 | `plusMaterialsMeta`（含 `TinyTree`） | — |

四档必须用 `adjustAuthoringPrompt` 的四条精确改写（`dsh-genui/src/authoring-prompt.ts:30-44`），否则官方 `genPrompt` 把「只输出 schemaJson / 总是生成卡片」设为最高优先级，会劫持普通问答；改写还包含防幻觉（未执行只能写「待执行」，禁止断言「已验证/已安装/已生效」）与 Mock 数据须标注「示例数据」。断言依据：`dsh-genui/tests/authoring-prompt.spec.ts:16-38`。

---

## 7. 人工 cmd 操作手册（AI 不代跑）— pnpm workspace 版

> **R5 修订（2026-11-05）**：本节命令已从 npm 口径**全部改为上层 monorepo 根目录的 pnpm 格式**。依据：仓库根 `D:\UCT\projects\uctoo` 是 pnpm workspace（`packageManager: pnpm@9.7.0`），根 `preinstall` 为 `npx only-allow pnpm`（会直接拒绝 npm install）；`apps/web-admin` 只是 workspace 中的一个包，包名 `tiny-pro-vue`。已核对两仓（`projects\uctoo` 私有开发 / `products\uctoo` 开源快照）的 `package.json`、`pnpm-workspace.yaml`、`.npmrc` 逐字一致，**本节命令在两仓通用**。
> 以下均为 **Windows cmd** 写法；若用 Git Bash，把续行符 `^` 换成 `\`、路径分隔符可用 `/`。
> 全程在**独立 cmd 窗口**执行；按用户全局约定，AI 不运行前端全量 build、不装依赖、不开浏览器、不提交 git。
> **每步请回传完整输出 / 报错日志**，AI 只做分析与修复建议。

### 三条 pnpm 红线（先看，能避掉整仓重装）

1. **所有 `pnpm install` / `pnpm add` 必须在仓库根 `D:\UCT\projects\uctoo` 执行**，不要 `cd apps\web-admin` 后单独装。`apps/pc-client/.npmrc` 的 `shamefully-hoist=true` 会派生整个 workspace 的 `publicHoistPattern=["*"]`，pnpm 把解析结果记进 `node_modules/.modules.yaml`；从子目录安装会让该值漂移，pnpm 判定 modules dir 不兼容并提示 `The modules directory ... will be removed and reinstalled from scratch`，**把 52 个 workspace 项目全部删掉重装**。该 `.npmrc` 自身注释也写死了「ALWAYS run pnpm install from the workspace root, never from a package directory」。
2. **不要用 npm**：根 `preinstall` 有 `npx only-allow pnpm`；即便在子目录跑 npm install 绕得过钩子，也会写出 `package-lock.json` 与一套和 pnpm 不兼容的 `node_modules`，后患更大。
3. **pnpm store 必须与仓库同盘（D:）**。步骤 0 的 `pnpm store path` 若返回 C: 盘路径，给本节所有 pnpm 命令临时追加 `--store-dir D:\.pnpm-store\v3`；**不要**写进全局或提交到仓库的 `.npmrc`（换机器即失效）。

另：`apps/web-admin/package-lock.json` 是 npm 时代的残留文件（2026-09-26），**pnpm 不读也不更新它**，不要用它判断安装是否成功。权威 lockfile 是根 `pnpm-lock.yaml`，其中 web-admin 的 importer 段为 `apps/web-admin:`。

### 步骤 0 · 环境与现状

```cmd
cd /d D:\UCT\projects\uctoo
node -v
pnpm -v
pnpm store path
git status --short
```

预期：`node` ≥ 20（用户独立 cmd 实测 `v23.10.0`；AI 侧沙箱为 `v22.22.2`，版本差异不影响本工程）、`pnpm` = `9.7.0`（与根 `packageManager` 一致）、`pnpm store path` 输出与仓库同盘的 D: 盘路径（实测合格）。`git status --short` 记录本轮已有改动（12 个文件：10 个 `package.json` + shim + vite config），以及上一轮 R2 遗留的 26 个未跟踪文件。

> 根 `pnpm-workspace.yaml` 含 `apps/*` 与 `apps/web-admin/src/lib/webmcp-sdk/packages/*`，**不含** `src/lib/genui-sdk/packages/*` —— 本地 genui-sdk 快照只是 vendored 源码、不是 workspace 项目。这也再次印证 §3 改它的 `version` 不会影响 pnpm 依赖解析。

### 步骤 0.5 · 先处置 `ERR_PNPM_PUBLIC_HOIST_PATTERN_DIFF`（R6，2026-11-05 人工实测）

**现象**：首次执行步骤 1 的 `pnpm add` 直接失败：

```
ERR_PNPM_PUBLIC_HOIST_PATTERN_DIFF  This modules directory was created using a different public-hoist-pattern value. Run "pnpm install" to recreate the modules directory.
```

换成只装一个包（`pnpm ... add @opentiny/genui-sdk-vue@1.4.0`）报同样错 ⇒ 与包名、依赖冲突、续行符都无关，是 **modules 目录元数据不一致**。

**根因（三方实测）**：

| 来源 | 实际值 |
|---|---|
| `node_modules/.modules.yaml:6684-6685`（现有 node_modules） | `publicHoistPattern: ['*']`、`hoistPattern: ['*']`（`prunedAt: Fri, 30 Oct 2026`，文件时间 11-05 06:07） |
| 根 `.npmrc:2-9`（在仓库根执行时 pnpm 读到的） | 8 条具体 `public-hoist-pattern[]=husky\|eslint\|...`；`pnpm config get public-hoist-pattern` 实测输出这 8 条 |
| `apps/pc-client/.npmrc:15` | `shamefully-hoist=true`，但**从仓库根执行时读不到它**，所以当前派生值不含 `['*']` |

pnpm 9.7.0 源码（`D:/nvm4w/nodejs/node_modules/pnpm/dist/pnpm.cjs`）实证：

- `applyDerivedConfig()`：`case true: config.publicHoistPattern = ["*"]` —— `shamefullyHoist === true` 会把派生值强制成 `['*']`；
- 判定处：`if (opts.forcePublicHoistPattern && !equals(modules.publicHoistPattern, opts.publicHoistPattern)) { if (opts.forceNewModules) purge...; else throw new PnpmError("PUBLIC_HOIST_PATTERN_DIFF", ...) }` —— `pnpm add` 走 `forceNewModules=false` 分支所以**抛错**，`pnpm install` 走 `forceNewModules=true` 分支所以**直接 purge 重建**。

⇒ 现有 node_modules 是早先按 `shamefully-hoist=true` 建的（很可能从 `apps/pc-client` 目录跑过 install）；现在从根按 8 条派生，两边对不上。**这正是 `apps/pc-client/.npmrc` 注释警告的漂移，但成因不是「本次从子目录装」，而是「历史 modules 目录与当前根配置不一致」。**

**处置（推荐：会话级对齐，零重建、不改任何文件）**：在**同一个 cmd 窗口**先设环境变量，让本次及后续所有 pnpm 命令都按 `['*']` 派生，与现有 `.modules.yaml` 一致：

```cmd
cd /d D:\UCT\projects\uctoo
set npm_config_shamefully_hoist=true
pnpm config get shamefully-hoist
```

第 3 行应输出 `true`。已在 AI 侧**只读**验证：`npm_config_shamefully_hoist=true pnpm config get shamefully-hoist` → `true`；等价写法 `pnpm --config.shamefully-hoist=true config get shamefully-hoist` → `true`；而 `pnpm --shamefully-hoist` 是**非法 flag**（pnpm 9.7.0 报 `Unknown option`），不要用。

> `set` 只在当前 cmd 窗口生效，关掉窗口即失效，**不写进任何 `.npmrc`、不进 git diff**。步骤 1~6 请在同一个窗口顺序执行。

**为什么不要直接按提示跑 `pnpm install`**：它确实能修好，但会 purge 并重建整个 `node_modules` —— 52 个 workspace 项目、数千个软链全部重来，还可能触发 electron 等 postinstall；store 虽有缓存不必重新下载，代价仍远大于增量装 3 个包。等 POC 跑通后再决定是否重建（见下方长期选型）。

**长期根治三条路（架构取舍，留给用户拍板，本轮不擅自改任何配置）**：

| 方案 | 做法 | 代价 / 风险 |
|---|---|---|
| **A 会话级对齐（当前采用）** | 每个 cmd 窗口 `set npm_config_shamefully_hoist=true` | 零改动；缺点是容易忘，忘了就再报这个错 |
| B 现状对齐配置（官方提示） | 在根跑一次 `pnpm install`（不带环境变量），按根 `.npmrc` 8 条重建 modules 目录 | 整仓重建；`apps/pc-client` 打包若从子目录跑会再次漂移；可能改动 `pnpm-lock.yaml` |
| C 配置对齐现状 | 把 `shamefully-hoist=true` 加进根 `.npmrc` | 改变整仓 hoist 语义（根 `.npmrc` 列 8 条具体 pattern 是有意为之），且 `apps/pc-client/.npmrc` 注释明确写「Do not move this line to another .npmrc」⇒ **不建议** |

预检通过后继续步骤 1；若仍报 `HOIST_PATTERN_DIFF`（另一个错误码）或任何新错误，回传完整日志，**不要自行 purge**。

### 步骤 1 · 安装 3 个官方依赖（D2）

```cmd
cd /d D:\UCT\projects\uctoo
set npm_config_shamefully_hoist=true
pnpm --filter ./apps/web-admin add --save-exact @opentiny/genui-sdk-vue@1.4.0 @opentiny/genui-sdk-core@1.4.0 @opentiny/genui-sdk-materials-vue-opentiny-vue@1.4.0
```

> **写成单行**：cmd 的多行 `^` 续行符必须位于行尾，粘贴时换行容易丢失（首次执行就是被合并成一行）。单行版完全避开这个坑；若已按步骤 0.5 在同一窗口 `set` 过，第 2 行可省略。

- `--filter ./apps/web-admin`（等价 `-F tiny-pro-vue`）只改这一个 workspace 包，不动其它 51 个项目。
- `--save-exact`（`-E`）让 `apps/web-admin/package.json` 写入精确 `1.4.0`，不带 `^`。
- 预期：`apps/web-admin/package.json` 出现三条精确依赖；**根 `pnpm-lock.yaml`** 的 `apps/web-admin:` importer 段新增对应三条；`apps/web-admin/package-lock.json` **不变**。
- 根 `.npmrc` 已有 `strict-peer-dependencies=false` / `auto-install-peers=true` / `dedupe-peer-dependents=true`，一般不会出现 npm 那种 `ERESOLVE`。若出现 peer 冲突：**不要**加 `--legacy-peer-deps`（那是 npm 参数，pnpm 不认），也不要加 `--force`，把完整日志回传，先判断是不是 `@opentiny/vue ~3.31.0` 与宿主 `^3.32.0` 的 peer 冲突。
- 若出现 `The modules directory ... will be removed and reinstalled from scratch`：**立刻 Ctrl+C**，说明 hoist / store 配置又漂移了，按步骤 0.5 复核后回传日志。

### 步骤 2 · 核对依赖树（D4-B 的关键证据）

```cmd
cd /d D:\UCT\projects\uctoo
pnpm --filter ./apps/web-admin ls --depth 1
pnpm --filter ./apps/web-admin why @opentiny/tiny-robot
pnpm --filter ./apps/web-admin why @opentiny/vue
dir /b node_modules\.pnpm | findstr /i "tiny-robot genui-sdk-vue"
node -e "const p=JSON.parse(require('fs').readFileSync('apps/web-admin/node_modules/@opentiny/genui-sdk-vue/package.json','utf8'));console.log('version=',p.version);console.log('exports=\n  '+Object.keys(p.exports).join('\n  '))"
```

> **pnpm 与 npm 的目录语义不同，这步最容易看错**：npm 把旧版本塞在 `.../genui-sdk-vue/node_modules/` 里，pnpm 则把每个版本放进根 `node_modules/.pnpm/` 的独立条目，再靠软链让每个包解析到自己那份。所以**判断多版本共存要看 `.pnpm` 条目，不要只看根 `node_modules/@opentiny` 顶层** —— 本仓 `shamefully-hoist=true` 会把其中一份提升上去，看顶层容易误判成「只剩一个版本」。

预期：

- `dir /b node_modules\.pnpm` 里同时出现 `@opentiny+tiny-robot@0.5.1_...` 与 `@opentiny+tiny-robot@0.3.3_...`（svgs / kit 同理），`@opentiny+vue@3.3x` 也可能出现两套；
- `pnpm why` 显示 `0.5.1` 由宿主 `tiny-pro-vue` 直接依赖、`0.3.3` 由 `genui-sdk-vue@1.4.0` 间接依赖，两条路径互不覆盖 → **方案 B 成立，不需要自包含 bundle**。若 `--filter` 下 `why` 无输出，改用 `pnpm why -r @opentiny/tiny-robot`；
- `node -e` 打印 `version= 1.4.0`，`exports` 含 `./renderer`、`./config-provider`（materials 同理含 `./materials` / `./meta`）。
- 若 `node -e` 报 `ENOENT`，说明软链没建到 `apps/web-admin/node_modules/@opentiny/`；回传 `pnpm why` 输出与 `dir` 结果，不要手工改从 `.pnpm` 抠路径。

### 步骤 3 · 静态核对本轮改动（R8 修订：禁用 pager + 限定路径）

```cmd
cd /d D:\UCT\projects\uctoo
git --no-pager diff -- "apps/web-admin/src/lib/genui-sdk/packages" "apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts" "apps/web-admin/config/vite.config.base.ts"
git --no-pager diff --check -- "apps/web-admin/package.json" "pnpm-lock.yaml" "apps/web-admin/config/vite.config.base.ts" "apps/web-admin/src/lib/genui-sdk/packages" "apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts"
```

预期：`git --no-pager diff` 显示 10 处 `version` 单行变更、shim 绝对路径 → 相对路径、vite 注释去掉盘符；`git --no-pager diff --check` 只输出 CRLF→LF 提示、**exit=0**（无 trailing whitespace / 冲突标记）。

> **R8 为什么改**：`core.pager` 未设置时 Git 默认启用 `less`，输出超过一屏会显示 `(END)` 并等待按键（退出键是小写 `q`），在 cmd 里极易被误认为卡死。全库 `git diff --check` 还会扫出 947 条既有空白错误（902 条来自被跟踪的 `log/opentiny-update.md`），与本轮改动无关、**不要修复**。**必须 `--no-pager` + 限定路径双保险**；脱困步骤与完整证据见 §7 R8。

### 步骤 4 · 类型检查

```cmd
cd /d D:\UCT\projects\uctoo
pnpm --filter ./apps/web-admin exec vue-tsc --noEmit
```

`vue-tsc@^1.8.27` 已在 web-admin 的 `devDependencies`，`pnpm exec` 直接调本地二进制，**不会**像 `npx` 那样临时联网下载。若 `--noEmit` 被 pnpm 当作自身选项吞掉，改用 `pnpm --filter ./apps/web-admin exec -- vue-tsc --noEmit`。若报 `Command "vue-tsc" not found`，说明依赖未装全（先在根执行 `pnpm install`），或直接跳过本步由步骤 5 的 build 代检，并回传报错。

### 步骤 5 · 全量构建

```cmd
cd /d D:\UCT\projects\uctoo
pnpm --filter ./apps/web-admin build
```

> 等价的根短命令：`pnpm build:web`（根 `package.json` 已定义为 `pnpm --filter ./apps/web-admin build`）。

预期：`dist/` 产出，无 `Could not resolve ...` / `Rollup failed to resolve import` / `Failed to resolve entry for package`，也无 `ERR_PNPM_*`。**特别注意**是否出现 `@opentiny/genui-sdk-vue/.../index.ts/renderer` 这类拼接错误 —— 出现即说明 alias 前缀陷阱还在（T-18 待做），先回传日志。

### 步骤 6 · 启动 dev + T-17 POC 冒烟（判定「能不能实际跑起来」）

```cmd
cd /d D:\UCT\projects\uctoo
pnpm --filter ./apps/web-admin dev
```

> 等价的根短命令：`pnpm dev:web`。端口 3031 由 web-admin 自己的 `dev` script 写死，与包管理器无关。

浏览器打开 `http://localhost:3031`。由 code 步产出的临时 POC 入口（如 `/poc-genui.html`）验证 V1'~V6'：

| 判据 | 预期 |
|---|---|
| V1' | 官方 `/renderer` + `/config-provider` + materials `/materials` 在 Vite 6 / Vue 3.5 / tiny-robot 0.5.1 / `@opentiny/vue ^3.32.0` 下能解析并渲染出一张卡片；确认 `tiny-schema-renderer` 是否需运行时独立安装（1.4.0 仅为 devDep） |
| V2' | 控制台无 Vue 重复实例警告（验证 `resolve.dedupe` 是否需要） |
| V3' | `@opentiny/vue 3.31` 与 `^3.32` 同图时样式不串；如串，判断能否用 CSS layer 隔离 |
| V4' | 0.3.3 与 0.5.1 在同一模块图**运行时**不争抢全局单例（若争抢 → 触发 §2.3 的局部隔离升级通道） |
| V5' | 既有 tiny-robot 0.5.1 组件、`HtmlArtifact.vue` iframe 沙箱、图片渲染器均正常（REQ-GENUI-12 回归） |
| V6' | 打开四档开关后，`streamText` 的 `baseURL` 不被切到未配置的 `genuiUrl` |

### 步骤 7 · 提交（仅当步骤 5/6 全绿）

```cmd
cd /d D:\UCT\projects\uctoo
git add apps\agentskills-runtime\specs\genui-chat-integration
git commit -m "docs(sdd): finalize genui-chat-integration R4 (D1-D4, version tags, hardcoded paths)"
git add apps\web-admin\src\lib\genui-sdk\packages\core\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\frameworks\vue\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\frameworks\react\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\frameworks\angular\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\materials\vue-opentiny-vue\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\materials\vue-element-plus\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\materials\react-antd\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\materials\angular-opentiny-ng\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\server\package.json
git add apps\web-admin\src\lib\genui-sdk\packages\skill-generator\package.json
git add apps\web-admin\src\lib\webmcp-sdk\packages\next-remoter\src\shims\tiny-robot-kit-shim.ts
git add apps\web-admin\config\vite.config.base.ts
git commit -m "chore(web-admin): align genui-sdk version tags to 1.4.0; remove hardcoded absolute paths"
```

> **还有一笔 D2 依赖变更要单独提交**：步骤 1 会改动 `apps/web-admin/package.json` 与根 `pnpm-lock.yaml`。建议在验证通过后单独成笔，例如：
> ```cmd
> git add apps\web-admin\package.json pnpm-lock.yaml
> git commit -m "feat(web-admin): add genui-sdk 1.4.0 deps (D2)"
> ```
> **不要**把 `apps/web-admin/package-lock.json` 加进来（npm 残留，保持原状），也不要提交 `node_modules/` / `dist/`。

> **别用 `git add apps\web-admin\src\lib\genui-sdk\packages` 整个目录**：本轮实测 `git status --short -- apps/web-admin/src/lib` 共 **38 项（26 个 `??` + 12 个 `M`）**，其中 `src/lib/tiny-robot` 下的 **26 个未跟踪上游新增文件** 与 `materials/vue-opentiny-vue/src/meta/materials/bundle.json` 的修改，是**上一轮 OpenTiny 版本同步（R2）遗留**，不属于本轮改动。请按上面精确路径 add；那批遗留按 `.codeartsdoer/specs/opentiny_version_sync/2026-11-incremental-sync.md` 单独提交或按需保留。

按铁律 16 分阶段提交、编译绿才提交；不提交 `dist/`、日志、构建产物；不 `push`、不 `reset --hard`。

---

### 步骤 1 实测复核（R7 · 2026-11-05）

> **复核对象**：`apps/web-admin/log/pnpminstall.txt`（101 行 / 6035 B；已被 `apps/web-admin/.gitignore:16 log/` 忽略，不进 git，无需清理）。
> **复核方式**：日志逐行 + `package.json` / `pnpm-lock.yaml` / `node_modules` 物理状态三方交叉验证，不只看结尾的 `Done in`。
> **结论**：**步骤 0.5 与步骤 1 执行正确，3 个官方依赖已真实落地，D2 完成**。日志**仅含这两步**，步骤 2~6 尚未执行，需继续。

#### R7.1 判据对照表

| # | 判据 | 实测证据 | 结论 |
|---|---|---|---|
| 1 | hoist 漂移已绕过 | 日志第 1~4 行 `set npm_config_shamefully_hoist=true` → `pnpm config get shamefully-hoist` = `true`；**未再出现** `ERR_PNPM_PUBLIC_HOIST_PATTERN_DIFF` | ✅ |
| 2 | `pnpm add` 正常结束 | `Done in 4m 22.8s` + `.  \| +244   -1`（链接阶段统计，非 lockfile-only 空跑） | ✅ |
| 3 | 精确版本写入声明 | `apps/web-admin/package.json:40-42` 三个依赖均为裸 `1.4.0`（`--save-exact` 生效，无 `^`） | ✅ |
| 4 | 权威 lock 更新 | `pnpm-lock.yaml` importer `apps/web-admin` L217-225 三条 `specifier: 1.4.0`；packages L6673-6680、snapshots L28447-28527 齐备 | ✅ |
| 5 | 包物理落地 | `apps/web-admin/node_modules/@opentiny/{genui-sdk-vue,genui-sdk-core,genui-sdk-materials-vue-opentiny-vue}` 均为 symlink → `.pnpm/@opentiny+genui-sdk-*@1.4.0...`；三个 `version` 均 `1.4.0` | ✅ |
| 6 | 官方 subpath 可用 | npm 包 `exports` 共 9 个键，全部指向存在的 `dist/*.js`；**`./renderer` → `dist/renderer.js`、`./config-provider` → `dist/config-provider.js` 均存在** | ✅ |
| 7 | D4 方案 B 双版本隔离 | `.pnpm` 中 `@opentiny+tiny-robot{,-kit,-svgs}@0.3.3` 与 `@0.5.1` **共 6 条并存**；`@opentiny+vue@3.31.0` 与 `@3.32.0` 并存 | ✅ |
| 8 | 配置零污染 | 根 `.npmrc`、`apps/pc-client/.npmrc`、`pnpm-workspace.yaml` 均无改动；`.modules.yaml` 仍记 `hoistPattern: ['*']` / `publicHoistPattern: ['*']` | ✅ |

#### R7.2 重大销项：`./renderer` 产物级证据（强于 R3 的源码静态分析）

对 npm 正式包 `dist/` 逐个 chunk 扫描裸依赖，结果：

```text
dist/renderer.js            → import { ... } from "./GenuiRenderer-f2_6u1TA.js"
dist/GenuiRenderer-*.js     → from "./injection-tokens-*.js"
                              from "@opentiny/genui-sdk-core"
                              from "vue"
dist/config-provider.js     → import from "./ConfigProvider-D6LFAgg5.js"
dist/ConfigProvider-*.js    → from "./injection-tokens-*.js"
                              from "@opentiny/tiny-robot"
                              from "vue"
dist/chat.types-*.js        → @opentiny/tiny-robot{,-kit,-svgs} + dist/style.css  （属 ./chat 子树，本工程不用）
```

三条结论：

1. **`@opentiny/tiny-schema-renderer` 无需补装**。它在 `genui-sdk-vue@1.4.0` 的 `package.json:95` 只是 `devDependency`，`./renderer` 链路里**零裸引用**（已 bundle 进产物）。T-01 / `research-dsh-genui-official.md` §8 中「运行时是否需独立安装 schema-renderer」的待验证项 **静态销项**，D2 仍是 3 个依赖、不扩为 4 个。
2. **`./renderer` 与 tiny-robot 零耦合**，从发布产物层面再次证实 R1 的 renderer-only 结论；官方 subpath（`./renderer`）取代手工源码切片完全成立，路线 F 无阻塞。
3. **`./config-provider` 确实引 `@opentiny/tiny-robot`，但被 pnpm 隔离**：该解析落在 genui-sdk-vue 自己的 `.pnpm` 目录内（实测其中 tiny-robot 三件套均 `0.3.3`、`@opentiny/vue` 为 `3.31.0`），宿主 web-admin 仍是 `0.5.1` / `^3.32.0`。这正是 D4 方案 B「精确分流 + 同图集成」要的效果，**不是冲突**。

⚠️ **仍需 `resolve.dedupe: ['vue']`（T-18 必需项，非可选优化）**：`.pnpm` 里存在 `vue@3.5.43_typescript@5.7.3`、`5.9.3`、`6.0.3` 三个 peer 变体目录（版本相同但物理路径不同），genui-sdk-vue 指向 `vue@3.5.43_typescript@5.9.3`。若不 dedupe，Vite 可能把不同路径的 Vue 打进同一构建图导致多实例、`provide/inject` 与组件注册失效。该项保持为 T-18 的硬性验收。

#### R7.3 日志警告逐条定性（均可忽略，无需处置）

| 警告 | 性质 | 处置 |
|---|---|---|
| `WARN  node_modules is present. Lockfile only installation will make it out-of-date` | filtered install 对非目标 importer 的常规提示；`+244 -1`、三个 symlink、`dist/*.js` 齐全证明已实际链接，并非 lockfile-only 空跑 | 忽略 |
| `33 deprecated subdependencies` + 整仓 peer 冲突（`hono@^4`、`vite`、`postcss`、`eslint`、`esbuild` 等） | 既有整仓状态，**无一条与 genui 相关**；本次未新增 peer 冲突 | 忽略，不改依赖 |
| `WARN  Failed to create bin at ...\@opentiny\webmcp-cli\dist\bin.js.EXE` | Windows 下 pnpm 为 `.js` bin 追加 `.EXE` 后缀的既有 WARN，属本地 `webmcp-cli` 包，与 GenUI 无关；不影响构建 | 忽略 |
| `Update available! 9.7.0 → 12.16.1` | 版本提示 | **不升级**，根 `packageManager` 锁 `pnpm@9.7.0` |

#### R7.4 状态与后续

- **已完成**：D2（3 个 npm 依赖）、步骤 0.5、步骤 1；阶段 2 路线 F 的**静态准入判据**（依赖闭环 / subpath exports / 双版本隔离）全部通过。
- **未执行**：步骤 2~6（依赖树 `pnpm why` 复核、`git diff --check`、`vue-tsc`、build、dev + POC 冒烟）、T-17 / T-18 code 步、git 提交。
- **下一步**：在**同一 cmd 窗口**（`set` 为会话级）按 §7 步骤 2→6 原样执行；步骤 2~6 不写 `node_modules`，新窗口亦可，但同窗口更稳妥。重点回传步骤 2 的 `pnpm why` 输出、步骤 4 `vue-tsc`、步骤 5 build 完整日志。
- **步骤 5 build 的性质必须说清**：当前**没有任何源码 import 这 3 个包**，build 通过只证明「新增依赖未破坏既有构建」，**不等于 GenUI 已接通**。`vite.config.base.ts` 的字符串 alias（前缀命中会把 `@opentiny/genui-sdk-vue/renderer` 拼成 `.../src/index.ts/renderer`）尚未精确化，属 T-18；真正接线在 code 步。
- **提交范围提醒**：本步骤产生 2 个应提交文件 —— `apps/web-admin/package.json`、`pnpm-lock.yaml`（`+244 -1`）；`log/pnpminstall.txt` 已被 gitignore，不用管。仍按 §7 步骤 7 的精确 `git add`，**不要整目录 add `src/lib`**（其中 26 个 `??` 是 R2 版本同步遗留）。
- **hoist 长期方案仍待拍板**：本次会话级 `set` **没有改写** `.modules.yaml`（仍是 `['*']`），因此**下次从根执行 `pnpm add` 仍需先 `set`**；§7 步骤 0.5 的 A/B/C 三选项保持待定，不影响 POC。


### 步骤 2 / 3 实测复核与分页器脱困（R8 · 2026-11-06）

> **复核对象**：`apps/web-admin/log/pnpminstall.txt`（被覆盖为 2030 行 / 134894 B，内容为步骤 2 `pnpm why` + 步骤 3 `git diff --check` 的终端回显）。
> **复核方式**：日志逐屏 + 进程表 + 仓库状态 + 限定路径只读复核。
> **结论**：**步骤 2 完全正确，D4 方案 B 的人工侧判据确认通过；步骤 3 命令本身无错，但被 Git 分页器 `less` 卡住，步骤 4~6 未执行。**

#### R8.1 步骤 2 复核（决定性证据）

| 命令 | 日志实测 | 判定 |
|---|---|---|
| `pnpm --filter ./apps/web-admin why @opentiny/tiny-robot` | `genui-sdk-vue 1.40` → **`0.3.3`**；`next-remoter`（本地 `file:`）→ **`0.5.1`**，两条链各自独立 | ✅ 双版本按依赖链隔离，无冲突 |
| `pnpm --filter ./apps/web-admin why @opentiny/vue` | genui 链下有 `@opentiny/vue 3.31.0`（含 `tiny-engine-builtin-component 2.11.0` peer）与 tiny-robot `0.3.3` 的 `3.32.0` peer；宿主链全部 `3.32.0` | ✅ 3.31 / 3.32 共存且不互相覆盖 |
| `dir /b node_modules\.pnpm \| findstr ...` | `@opentiny+genui-sdk-vue@1.4.0_...` 1 条 + tiny-robot 三件套 `0.3.3` / `0.5.1` **6 条** | ✅ 与 R7 的 AI 侧复核逐条一致 |

⇒ **D4 方案 B 的静态准入判据在人工侧独立复现，路线 F 的前提成立**，不需要升级为自包含 bundle / custom element。

#### R8.2 「卡住、按什么快捷键都没用」的根因 —— 不是 Git 算不完，是 `less` 在等退出键

硬证据（四条互证）：

1. 日志中出现 **18 处 `(END)`**（1044、1096、…、1979 行），最后一屏只剩 ` ESC` —— `(END)` 是 `less` 分页器的标准提示。
2. `git config --get core.pager` **未设置** ⇒ Git 默认启用 `less`；用户独立 cmd 里没有 `GIT_PAGER` / `PAGER`，输出一旦超过一屏就进分页器。
3. 进程表实测：`less`（PID 7804，CPU 9.16）与两个 `git` 进程（PID 932 / 9876）**自 2026-11-05 21:09 起仍存活** ⇒ 程序没死，只是在等按键。
4. `Esc` **不是** `less` 的退出键（它是组合键前缀），`Ctrl+C` / `Enter` / 方向键在 `less` 里也不负责退出 —— 这正是「按什么都没用」的原因；日志末尾那个 ` ESC` 就是用户按 Esc 被 pager 吃掉的痕迹。

> **为何此前未预见**：AI 侧 shell 的 `GIT_PAGER=cat` / `PAGER=cat`，git 输出不分页，所以 §7 初版命令没加 `--no-pager`。这是文档疏漏，R8 已修正。

#### R8.3 脱困操作（按优先级，先做第 1 步）

1. **鼠标点一下 cmd 窗口内部让焦点回来**；若标题栏显示「选择 / 标记」（Windows 控制台快速编辑模式），先按 `Esc` 或 `Enter` 退出选择模式（该模式下按键根本传不到 `less`）。然后按 **小写 `q`** —— `less` 的标准退出键。
2. `q` 无效 → 按 `Ctrl+C`（可连按两次），或 `Ctrl+Break`。
3. 仍无效 → **另开一个 cmd 窗口**执行 `taskkill /IM less.exe /F`（git 会随之结束）；或直接点原窗口的 `X` 关闭。
4. **可以放心中断**：`git diff` / `git diff --check` 都是**只读**命令；实测 `.git/index.lock`、`MERGE_HEAD`、`CHERRY_PICK_HEAD` 均不存在，**不会损坏仓库、不需要修复**。
5. 关闭 cmd 的「快速编辑模式」可避免同类假死：窗口标题栏右键 → 属性 → 选项 → 取消勾选「快速编辑模式」（或改用 Windows Terminal）。

#### R8.4 防复发：§7 步骤 3 命令已改（本轮唯一命令口径修订）

```cmd
cd /d D:\UCT\projects\uctoo
git --no-pager diff -- "apps/web-admin/src/lib/genui-sdk/packages" "apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts" "apps/web-admin/config/vite.config.base.ts"
git --no-pager diff --check -- "apps/web-admin/package.json" "pnpm-lock.yaml" "apps/web-admin/config/vite.config.base.ts" "apps/web-admin/src/lib/genui-sdk/packages" "apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts"
```

双保险：**`--no-pager` 禁用分页器** + **限定路径只扫本轮改动文件**。不要跑全库 `git diff --check`；也不要改全局 `core.pager`（会影响所有 git 输出，副作用大于收益）。

#### R8.5 那 947 条空白错误是什么（**不要去修**）

全库 `git diff --check` 报 **947 条 `trailing whitespace`** + **57 条 `CRLF will be replaced by LF` 警告**，按文件统计：

- **902 条** → `apps/web-admin/log/opentiny-update.md`（上游更新日志本身是 git diff 输出，CRLF 行尾被判尾随空白，属被跟踪的历史文件）；
- **45 条** → `apps/agentskills-runtime/README_cn.md`；
- 其余为零星 CRLF 警告。

**全部与本轮 GenUI 改动无关**，是仓库既有状态。全库检查因此返回非零退出码（若用 `&&` 串联会中断后续命令），但**不是构建阻塞项，也不要批量清理**（会污染上游日志、制造巨大无关 diff）。

限定路径复核结果：`git --no-pager diff --check -- <本轮 5 组路径>` **exit=0**，仅有 CRLF→LF 提示；10 个 `package.json` JSON 合法性复核 **10/10 通过**、`version` 均 `1.4.0`。⇒ **本轮改动文件干净**。

#### R8.6 状态与下一步

- **已完成**：步骤 1（安装）、步骤 2（依赖树，人工侧确认）、步骤 3（静态核对，AI 侧已用 `--no-pager` 等价复核通过）。
- **未执行**：步骤 4 `vue-tsc`、步骤 5 build、步骤 6 dev + POC 冒烟（日志中无任何相关输出）、T-17 / T-18、git 提交。
- **下一步**：脱困后**从步骤 4 继续即可**，步骤 2/3 不必重跑：

```cmd
cd /d D:\UCT\projects\uctoo
pnpm --filter ./apps/web-admin exec vue-tsc --noEmit
pnpm --filter ./apps/web-admin build
pnpm --filter ./apps/web-admin dev
```

  步骤 4~6 不写 `node_modules`，**无需再 `set npm_config_shamefully_hoist=true`**（该变量只对 `pnpm add` / `install` 这类写操作必要）。重点回传 `vue-tsc` 与 build 的完整日志；步骤 5 build 通过仍只代表「新增依赖未破坏既有构建」，**不等于 GenUI 已接通**（alias 精确化属 T-18）。


### 步骤 4 / 5 / 6 人工验证回执与状态销项（R9 · 2026-11-06）

> **复核对象**：用户回传结论「以上命令已经正常执行完成，没有出现报错和异常，web 应用启动运行正确」。
> **证据性质**：本轮**未回传步骤 4/5/6 终端日志**（`apps/web-admin/log/pnpminstall.txt` 仍是 04:18 的步骤 2/3 内容、134894 B，`log/` 下无新增文件）。AI 侧只做**只读痕迹复核**，不代跑 `vue-tsc` / build / 浏览器。
> **结论**：**§7 步骤 0~6 的人工执行链已走完，无阻塞**；D2 依赖安装、D4 方案 B 静态准入、`vue-tsc` / build / dev 启动三层验证通过，**具备进入 code 步的条件**。但 GenUI 尚未接线，见 R9.3。

#### R9.1 AI 侧只读痕迹（4 条）

| # | 检查 | 实测 | 判定 |
|---|---|---|---|
| 1 | 构建产物 | `apps/web-admin/dist/index.html` 与 `dist/assets/` 时间戳 **2026-11-06 04:44~04:45**，`assets/` 共 **1124 个文件** | ✅ 步骤 5 build 确实产出，非空跑、非旧产物 |
| 2 | dev server | `Get-NetTCPConnection -LocalPort 3031 -State Listen` → `0.0.0.0:3031`，OwningProcess `28360` | ✅ 步骤 6 dev 已起且仍在监听（按「看监听套接字、不看进程在不在」判据） |
| 3 | 依赖声明 | `apps/web-admin/package.json` 三个 `@opentiny/genui-sdk-*` 均为裸 `1.4.0` | ✅ D2 精确锁未被后续命令改写 |
| 4 | 工作区 | 限定路径 `git status --short` 共 **15 个 `M`**：10 个 genui `package.json` + shim + vite config + `package.json` + `pnpm-lock.yaml` + `materials/.../bundle.json`（**R2 版本同步遗留，非本轮**） | ✅ 无意外新增 / 删除 |

> 步骤 4 `vue-tsc --noEmit` 不产出文件、也没留日志，**只能采信用户回传的「无报错」结论**；这是本轮唯一没有客观痕迹的一步，如实标注，不冒充已复核。

#### R9.2 步骤销项表

| 步骤 | 内容 | 状态 |
|---|---|---|
| 0 / 0.5 | 环境 + hoist 会话级对齐 | ✅ R6 / R7 |
| 1 | 3 个官方依赖安装 | ✅ R7 |
| 2 | `pnpm why` / `.pnpm` 双版本隔离 | ✅ R8 |
| 3 | `git diff --check`（`--no-pager` 修正后） | ✅ R8 |
| 4 | `vue-tsc --noEmit` | ✅ **本轮**（用户回传无报错；无日志） |
| 5 | `pnpm --filter ./apps/web-admin build` | ✅ **本轮**（用户回传无报错 + `dist` 痕迹） |
| 6 | `pnpm --filter ./apps/web-admin dev` | ✅ **本轮**（用户回传启动正常 + 3031 监听痕迹）；**V1'~V6' 冒烟未执行** |
| 7 | 分阶段提交 | ⏸ 未执行，待用户决定 |

#### R9.3 必须守住的边界（别把这轮结果读成「GenUI 已实装」）

1. **目前没有任何源码 import 这 3 个包**。build / dev 通过只证明「新增依赖没有破坏既有应用」，**不代表 GenUI 渲染器进了聊天链路**。
2. `vite.config.base.ts` 三条 genui alias 仍是**字符串前缀命中**，官方 subpath 会拼成 `.../src/index.ts/renderer`；精确正则化 + `resolve.dedupe: ['vue']` 属于 **T-18**，尚未动。
3. 步骤 6 的 **V1'~V6' POC 冒烟判据仍未验证**：POC 入口（如 `/poc-genui.html`）要由 code 步产出才有得测。本轮只确认「dev server 起来了、页面能正常用」，没有验证官方 `./renderer` 在真实浏览器里出卡片、Vue 单实例、样式隔离、0.3.3/0.5.1 运行时共存。§8 的未验证项**继续保留**。
4. 四档开关、解析层三特性、`adjustAuthoringPrompt`、`ICustomAction` 回传、协议层接线**全部尚未写实现代码**；`spec.md` / `design.md` 的 12 条 REQ 仍停在验收定义层。

#### R9.4 下一步（两条路，等用户拍板）

- **A（推荐）进入 code 步**：从 T-17（POC 入口 + V1'~V6' 冒烟）与 T-18（alias 精确化 + `resolve.dedupe`）开始，把官方渲染器真正接进聊天。这一步会**改源码**，需用户回复「继续」后动手。
- **B 先提交已验证的变更**：按 §7 步骤 7 精确 `git add apps/web-admin/package.json pnpm-lock.yaml` 单独成笔；文档与各 `package.json` 改动另成一笔。**不要整目录 add `src/lib`**（26 个 `??` 是 R2 遗留）。AI 不代提交。


### R10 · code 步首轮交付：最小接线 + POC 冒烟入口（2026-11-06）

> **触发**：用户回传「两个 log 文件已更新，最后就是正确运行的状态」+「请继续 genui 集成工程的后续开发任务」⇒ 闸口放行，进入 code 步。
> **范围**：**T-18 最小接线 + T-17 POC 入口**；**不含**四档开关 / 解析层 / prompt 改写 / 动作回传的实现代码（T-19~T-21）。

#### R10.1 R9 证据补正（用户更新日志后）

`apps/web-admin/log/pnpminstall.txt` 已覆盖为 **1808 B / 05:29**，内容是步骤 5 build 尾部 + 步骤 6 dev 启动：

- `✓ built in 15m 41s`；`Some chunks are larger than 2000 kB` 是既有体积警告，不是解析失败；末尾 `[@vue/compiler-sfc] defineEmits is a compiler macro...` 是提示，不是错误。
- `✅ 本地依赖已是最新,跳过构建` ⇒ localDepsPlugin 未重建；`Re-optimizing dependencies because lockfile has changed` 是装 3 个依赖后的正常行为；`VITE v6.4.4 ready in 34995 ms` ⇒ `http://localhost:3031/` 可用，与 R9 的 3031 LISTEN 痕迹一致。
- **步骤 4 `vue-tsc` 仍无日志**，继续只采信用户回传结论，不冒充复核。
- **只找到这一个更新的日志文件**：`log/build.txt` 时间戳仍是 11-02。若另一个日志在别处，需用户提供路径才能补证。

#### R10.2 执行顺序修订（架构判断：先说再做）

文档原顺序是「T-17 POC 通过 → T-18 接线」。实测 `config/vite.config.base.ts` 原 L67/72/76 三条 genui alias 是**字符串 find**，会把官方 subpath `@opentiny/genui-sdk-vue/renderer` 拼成 `src/lib/genui-sdk/.../src/index.ts/renderer`。也就是说 **POC 页要能 import 官方 subpath，必须先停掉这三条 alias**，否则 V1' 连解析阶段都到不了。因此本轮把 T-18 的「最小接线」前置、与 T-17 合并交付；T-18 剩余的**按 importer 分流 / CSS layer 隔离**仍按 POC 结果决定是否启用（§2.3 升级通道，不预先承担成本）。

#### R10.3 代码改动清单（本轮落盘）

| 文件 | 改动 | 依据 |
|---|---|---|
| `apps/web-admin/config/vite.config.base.ts` L47-71 | **删除三条 genui alias**：vendored 源码退出运行时模块图，裸包名与 subpath 统一交 npm `1.4.0` + package exports 解析 | D1 / `design.md` §13.4 第 1 条 |
| 同文件 L47-57 | `@opentiny/vue-icon` / `@opentiny/vue-theme` 字符串 find → `/^…$/` 精确正则 | materials 内部 `import '@opentiny/vue-theme/theme-tool'` 会被前缀误拼到宿主 3.32 目录 |
| 同文件 L92-95 | 新增 `resolve.dedupe: ['vue', '@vue/shared']`；**刻意不** dedupe `@opentiny/vue` | `.pnpm` 三个 vue peer 变体需单实例；3.31/3.32 共存是 V3' 前提 |
| 同文件 L99-107 | `server.fs.allow` 增加仓库根 `node_modules`（`../../../node_modules`） | pnpm 虚拟存储真实路径在根 `.pnpm`，不放行 dev 打开 POC 页会 403 |
| `apps/web-admin/poc-genui.html`（新增） | 根级临时 POC 入口；**不进生产构建**（`optimizeDeps.entries` 固定 index.html） | T-17 |
| `apps/web-admin/src/poc-genui/main.ts`（新增） | 只 `createApp(PocGenui)`，不引主应用 router / pinia / seed / API 拦截 / UnoCSS | 最小变量，报错可直接归因依赖链 |
| `apps/web-admin/src/poc-genui/PocGenui.vue`（新增） | 官方 `/renderer` + `/config-provider` + materials `/materials`；四档物料切换、两种 schema 形态、流式未闭合、`ICustomAction` 手动回传、V1'~V6' 自检面板 | T-17 |

**未动**：`TinyRobotChat.vue`、主应用 `src/main.ts`、`streamText`、`package.json`、`pnpm-lock.yaml`；`optimizeDeps.entries` 保持 `index.html`；`@opentiny/tiny-robot*` 保持 **0.5.1**；三条 `tiny-robot*` 字符串 alias 保持原样（V4' 观察点）。

#### R10.4 写实现前的官方包实测依据

1. materials `/materials` 导出 **`miniMaterials` / `materials` / `plusMaterials`** 三套 ⇒ **D3 四档的物料侧已有官方实现**，`off` 只需不注入 prompt，不必自建组件白名单。
2. `GenuiRenderer` 产物裸依赖仅 `vue` + `@opentiny/genui-sdk-core` + 同包 chunk；`injection-tokens-*.js`（304 KB）已把 `tiny-schema-renderer` 打进包内，全文件无裸 import ⇒ **R7 静态销项在产物级二次确认，无需第 4 个依赖**。
3. `GenuiConfigProvider` 有一条 `import { ThemeProvider } from '@opentiny/tiny-robot'`。宿主 `@opentiny/tiny-robot` 字符串 alias 仍会把官方包内部引用劫持到 vendored 0.5.1；已确认 `src/lib/tiny-robot/packages/components/src/index.ts:115` 确实导出 `ThemeProvider`，因此**能解析**，但 0.3.3/0.5.1 运行时兼容性交给 **V4'** 判定 —— 这是是否启用 T-18 第 4 点「按 importer 分流」的唯一触发条件。
4. schema 结构依据 `core` 的 `Node` / `RootNode`（`componentName` / `props` / `children`）与官方 meta.js 的 snippets（`TinyButton`）；POC 页提供「单组件根」与「Page 容器」两种形态，避免只押一个猜测。
5. **静态语法校验（非全量 build）**：`esbuild.transformSync` 转译 2 个 TS 文件通过；`@vue/compiler-sfc` 的 parse / compileScript / compileTemplate 错误数均 **0**。这**不等于** `vue-tsc` 类型检查通过。
6. **删除三条 alias 的零回归依据（实测扫描）**：遍历 `apps/web-admin/src`（排除 `src/lib`）的 `.ts/.vue/.js`，含 `@opentiny/genui-sdk` 的文件 **0 个**；`src/lib` 内仅 2 处 —— `tiny-robot-kit-shim.ts:4` 是注释、`next-wxt/entrypoints/sidepanel/App.vue:9` 是浏览器扩展 sidepanel 的 `RENDERER_SETTINGS_KEY` import（不进 web-admin Vite 构建图：`optimizeDeps.entries` 固定 index.html；且 Vite alias 不影响 `vue-tsc` 的模块解析）。npm 1.4.0 `dist/index.d.ts:1623` 确实导出该符号，与步骤 4「`vue-tsc` 无报错」一致。

#### R10.5 人工验证步骤（本轮 AI 不代执行）

dev server 已在 3031 运行；改 `vite.config.*` 会触发 Vite **自动重启**，等终端重新出现 `VITE v6.4.4 ready` 后再操作：

1. 打开 `http://localhost:3031/poc-genui.html`。首次访问可能触发一次 `new dependencies optimized` 自动刷新（POC 页不在 `optimizeDeps.entries` 里），**再刷新一次**即可。
2. 看自检面板 **V1'**：期望 `pass`。**R12 更正（覆盖 R11 更正）**：默认 schema 已改为 `Page 根 + state/methods + children`（`genPrompt` 强制契约），「单组件根」才降级为负向对照。若仍 fail，回传组合提示条、`DOM=` 片段与新增的 `【停在 loading 占位】` / `【未出卡片】` 定位提示，见 §7 R12.5。**R13 回执：该复测已由 `genui6.png` 完成并 `pass`，本步骤销项。**
3. 依次切 `mini / standard / plus / off`、勾「流式未闭合」、点「模拟 action 回传」，回传**控制台全部输出**与自检面板截图（V2'/V3'/V4' 靠告警与人工比对判定）。
4. 回主应用 `http://localhost:3031/` 确认 **V5'**（tiny-robot 0.5.1、`HtmlArtifact.vue` iframe、图片渲染器无回归）。**V6'** 仍不可测：四档开关与 `streamText` 接线属 T-19。
5. 判据回填 `poc-report.md`；随后执行 `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit`。**POC 阶段可先不跑 build**（已知耗时 15m41s），等 T-19~T-21 接线完成再跑一次 `pnpm --filter ./apps/web-admin build`。

> **build / `vue-tsc` / 浏览器实测一律由用户在独立 cmd 执行并回传结果，AI 不代跑、不代判通过**（用户全局约定）。


### R11 · 首轮 POC 三张截图复核：V1' 未被测到，判据页已修正（2026-11-06）

> **⚠️ R12 重要更正**：本节的「`fail` 均不构成集成失败」**只对 genui1~3 成立**，且当时用户还提供了第 4 张 `genui4.png`（06:28）但未随本轮给出。`genui4`（mini / 单组件根 / 完整 JSON）与 `genui5`（standard / 单组件根 / 完整 JSON）是**有效组合下的真实 fail**，根因见 §7 R12。本节关于「schema 形态」与「Page」的两条结论已被推翻，**不得作为决策依据**；判据页的 `skip` 语义与流式独立判据仍然有效。

用户回传 `apps/web-admin/log/genui1.png`（06:21）、`genui2.png`（06:24）、`genui3.png`（06:25）。**结论：三张图的 `fail` 均不构成「官方 1.4.0 集成失败」，是 POC 判据设计缺陷 + 操作组合未覆盖 V1' 成立条件。** AI 侧未跑浏览器，以下为截图转录 + 官方产物源码/运行时实测。

#### R11.1 三张截图逐图复核

| 图 | 控制区实测组合 | 自检面板 V1' 原文 | 判定 |
|---|---|---|---|
| genui1 | `standard` / 单组件根 / **流式未闭合已勾选** | `fail — 容器已挂载；文本=""；子节点=1` | **V1' 不适用**（流式），非集成失败 |
| genui2 | `standard` / **Page 容器** / **流式未闭合已勾选** | `fail — 容器已挂载；文本=""；子节点=1` | **V1' 不适用**（流式 + 负向对照） |
| genui3 | **`off`（不渲染）** / 单组件根 / 完整 JSON | `fail — 未找到 .schema-render-container（渲染器未挂载或模块加载失败）` | **V1' 不适用**（`v-if` 不挂载，按设计） |

三图一致的**正向硬证据**（这是本轮真正验到的东西）：

- `.schema-render-container` 在 genui1/2 中确实存在 ⇒ 官方 `/renderer` subpath **解析并挂载成功**，T-18 删 alias + 精确正则 + `resolve.dedupe` 生效；
- `Vue 3.5.43；捕获告警 0 条` ⇒ **V2' 通过**（无 inject / duplicate / 重复实例告警）；
- `档位 standard，注入组件 54 个` ⇒ `GenuiConfigProvider` → injection token `PS as b` → renderer `inject` 链路打通，官方 `mergeMaterials(materials)` 生效；
- `action 回传日志` 多条 `ping params={"from":"poc-button"} contextKeys=source` + `返回值=pong` ⇒ `ICustomAction.execute` 手动回传**通过**；
- 控制台捕获 `(暂无)`、页面无白屏、无 `ThemeProvider` / tiny-robot 报错 ⇒ **V4' 在 POC 作用域内通过**（0.3.3 的 `ThemeProvider` 正常加载）。

#### R11.2 为什么流式状态必然空白（运行时实测，非推测）

AI 用 Node 直接调用官方 core 产物（`genui-sdk-core/dist/index.js`）实测 `SINGLE_SCHEMA` 与其 45% 截断串：

| 输入 | `repairJson().state` | `DeltaPatcher.patchWithDelta(state, value, complete)` 结果 |
|---|---|---|
| 完整 JSON | `success-parse`（`complete=true`） | `{"componentName":"TinyButton","props":{"text":"GenUI 1.4.0 POC 卡片","type":"primary"}}` |
| 截断 JSON | `repaired-parse`（`complete=false`） | `{"componentName":"TinyButton"}` —— `props` 被 `requiredCompleteFieldSelectors` 剥掉 |

`dist/GenuiRenderer-f2_6u1TA.js:76-103` 的 watch 逻辑也核实：当 `content` 是字符串时 **`isJsonComplete` 参数根本不参与**，完整度完全由 `repairJson` 的 state 决定（非字符串才读 `s`）；`generating=true` 时注入的 CSS 又把 `.loading-warp` 显式 `display:none`。三者叠加 ⇒ **空白但无异常，正是「流式未闭合不白屏」的预期表现**。首轮把这种状态自动判成 V1' `fail`，是判据写错了。

#### R11.3 两个新增的官方事实（写进 §8 风险项）

> **⚠️ R12 推翻**：下面第 1 条把 `Page` 判成「负向对照 / 只是错误兜底结构」是**误判**；由它推出的 §8 第 4 条「契约担忧下调」同样作废。`Page` 是 `genPrompt` **强制的根节点名**，渲染器内部把它包成 `componentName:"div"` 的虚拟根，本来就不该出现在 materials 映射里。正确结论见 §7 R12.1 / R12.2，§8 第 4 条已改写。第 2 条「snippets 与单组件根同构」是事实，但**推不出「顶层 content 契约正确」**——snippets 是物料编辑器片段。原文保留备查。

1. **官方物料没有 `Page` / `Text` 组件**：`dist/materials-a4hqPMju.js` 的 `y` 映射是 **54 个纯 `TinyXxx`**；`dist/meta.js` 搜索 `componentName":"Page"` 命中 **0**。`GenuiRenderer` 里的 `{componentName:"Page",children:[{componentName:"Text"}]}` 是**错误兜底结构**，不是物料契约。故「Page 容器」只能当负向对照，不能作为 V1' 正式判据。
2. **单组件根的格式是对的**：`meta.js` 官方 snippet 原文 `{"componentName":"TinyButton","props":{"text":"按钮文案"}}`，与 POC 的 `SINGLE_SCHEMA` 同构；`y.TinyButton = @opentiny/vue-button` 键名匹配。§8 第 4 条「`Page/state/children` low-code 契约是否一致」的担忧因此下调，但 `genPrompt` 实际输出形态仍未实测。

> 另记一个**非阻断**发现：materials 产物有 `import ... from "@opentiny/vue-theme/theme-tool"`（无扩展名）。Node 原生 ESM 严格解析会报 `ERR_MODULE_NOT_FOUND`，但 Vite 有 `resolve.extensions` 补全 ⇒ 浏览器侧解析成功（否则页面会白屏、组件数不会是 54）。**不要**为这个 Node 报错去改 alias 或补依赖。

#### R11.4 POC 判据页修正（本轮代码改动）

只改 `apps/web-admin/src/poc-genui/PocGenui.vue`，**不碰主应用、不碰 `vite.config.*`、不碰依赖**：

| 改动 | 内容 |
|---|---|
| 新增 `skip` 判定 | `v1SkipReason` computed：`off` 档 / 流式未闭合 / Page 负向对照 ⇒ V1' 显示 `skip` + 具体理由，不再误报 `fail` |
| 新增自动判据 | 「流式未闭合不白屏」独立成行：容器存在 + 无 `[error]` ⇒ `pass`，把首轮两张图的正确语义显式判出来 |
| 新增组合提示条 | 控制区实时显示 `档位 / schema / 流式` 与「V1' 有效判定条件成立」或「V1' 不适用：…」，避免再选错组合 |
| 诊断增强 | fail 时附带 `root.innerHTML` 前 200 字符，替代原来只有「子节点=1」的不可定位信息 |
| 文案纠偏 | schema 下拉改为「单组件根（官方 meta snippets，V1' 正式判据）」/「Page 容器（负向对照，官方物料无 Page）」；`off` 档物料行显示「未注入（渲染器未挂载）」（**R11 时点文案；R12 已把两种形态角色互换，见 §7 R12.4**） |

静态校验：`@vue/compiler-sfc` 的 parse / compileScript / compileTemplate / compileStyle 错误数均 **0**（不等于 `vue-tsc` 类型检查通过）。

#### R11.5 判据销项与最小复测

| 判据 | 本轮结论 | 依据 |
|---|---|---|
| V1' subpath 解析 + 出卡片 | **解析通过；出卡片未测到** | 容器挂载成功；三图无「standard + 单组件根 + 完整 JSON」组合 |
| V2' Vue 单实例 | **通过** | `Vue 3.5.43`、告警 0 条 |
| V3' 3.31 / 3.32 样式 | **未测** | 渲染区空白，无按钮可比 |
| V4' 运行时单例 | **POC 内通过**，完整结论待 V5' | 无 tiny-robot / ThemeProvider 报错 |
| V5' 主应用回归 | **未做** | 截图均在 `/poc-genui.html` |
| V6' baseURL | **不可测** | 四档开关 / `streamText` 属 T-19 |

**最小复测（只需一步截图）**：刷新 `http://localhost:3031/poc-genui.html` → 保持默认 `standard` / 单组件根 / **不勾**「流式未闭合」（组合提示条应显示绿色「V1' 有效判定条件成立」）→ 回传自检面板截图。若仍为 `fail`，新增的 `DOM=` 片段可直接定位是组件未渲染还是 props 未生效。之后回 `/` 看 V5'，再跑 `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit`。

> **⚠️ 本段已被 §7 R12.5 覆盖**：genui4/5 正是按这个组合复测的，结果是真 fail —— 「单组件根」缺顶层 `children`，不是有效 schema。正确默认组合应为 **`standard` / `Page` 根 + `children` / 完整 JSON**。**R13 补充**：该组合已由 `genui6.png` 复测通过（V1' = `pass`），本段的最小复测清单全部销项。

**闸口不变**：V1' 未拿到 `pass` 前，**不进 T-19**（四档开关 / 解析层 / prompt / 回传接线）。按 `poc-report.md` 阶段准入规则，V1' 真失败才回退阶段 1 路线 C；本轮三图不构成该条件。


### R12 · genui4 / genui5 复核：V1' 真失败，根因是顶层 schema 写错（2026-11-06）

用户回传 `genui5.png`（06:54）；复核目录时另发现上一轮未提供的 `genui4.png`（06:28）。**结论：这两张是有效组合下的真实 V1' fail，R11「不构成集成失败」的结论被推翻；但根因是 POC 喂给渲染器的 schema 形态不对，不是官方 1.4.0 渲染器能力问题，因此也无需回退阶段 1 路线 C。**

#### R12.1 两张截图转录

| 图 | 组合 | V1' 原文 | 判定 |
|---|---|---|---|
| genui4（06:28，旧版 POC） | `mini` / 单组件根（meta snippets）/ 完整 JSON / 流式未勾选 | `fail — 容器已挂载；文本=""；子节点=1` | 有效组合，**真 fail** |
| genui5（06:54，R11 判据页已生效） | `standard` / 单组件根（官方 meta snippets，V1' 正式判据）/ 完整 JSON / 流式未勾选；组合条**绿色**「V1' 有效判定条件成立」 | `fail — 容器已挂载；文本=""；子节点=1；DOM="<div data-v-4cf1cd88="" class="loading-warp"><div ... class="loading"><span ...>` | 有效组合，**真 fail，且 DOM 给出决定性线索** |

genui5 同时确认 R11 的判据页改动全部生效（新下拉文案、绿色组合条、「流式未闭合不白屏」行显示 `idle — 未勾选，本项不适用`、物料 54 个、Vue 3.5.43 / 0 告警、ping/pong 正常、content 为完整 `{"componentName":"TinyButton","props":{"text":"GenUI 1.4.0 POC 卡片","type":"primary"}}`）。**两份独立证据（mini 与 standard 档）排除档位因素。**

#### R12.2 根因：`SchemaRenderer` 只按顶层 `children` 决定是否渲染

`dist/injection-tokens-DDgspg4x.js`（`CS` = `SchemaRenderer`，由 renderer `import { l as D }` 引用）：

```js
// setup: const _ = reactive({});  U(schema) 里 Object.assign(_, M) 浅拷贝顶层字段
render() {
  const n = { componentName: "div", props: this.pageSchema.props || {}, children: this.pageSchema.children };
  return this.pageSchema.children?.length ? xo(Rw, { schema: n, parent: this.pageSchema }) : [xo(x_)];
}
```

`x_` 就是 `class="loading-warp"` 的占位组件（同文件 `:128500`，带 `data-v-4cf1cd88`，与 genui5 的 DOM 完全对上）；而 `GenuiRenderer` 注入的 CSS 又把 `.loading-warp` 设为 `display:none` ⇒ **视觉全空白、控制台零报错**。

我们喂的 `{componentName:"TinyButton", props:{...}}` **没有顶层 `children`**，`Object.assign` 后 `pageSchema.children === undefined` ⇒ 永远走 loading 分支。顶层 `componentName` 在这个 render 里根本没被读取。

Node 复刻该分支的实测（不是推测）：

| schema | `pageSchema.children` | `SchemaRenderer.render()` |
|---|---|---|
| 新：`Page` 根 + `children:[TinyButton]` | `[{componentName:"TinyButton",props:{text,type}}]` | `xo(Rw)` 递归渲染 children |
| 旧：单组件根 | `undefined` | `[xo(x_)]` 只输出 `.loading-warp` |

`DeltaPatcher` 对完整 `Page` 根 schema 实测输出 `success-parse` + 完整 children；对 45% 截断串输出 `children: []` ⇒ 流式时仍按设计停在 loading，R11 的流式判据语义不受影响。

#### R12.3 官方契约：`genPrompt` 强制 `Page` 根（推翻 R11 两处误判）

`genui-sdk-core/dist/index.js` 的 `genPrompt` 规则原文：

> `- schemaJson 必须是一个根节点 \`componentName\` 为 \`Page\` 的 JSON`
> `- \`state\` 和 \`methods\` 字段必须紧跟 \`"componentName": "Page",\` 之后，请务必先生成 \`state\` 和 \`methods\` 字段，再使用。`
> `- \`children\` 不能放到 \`props\` 里，必须是数组或字符串`
> `- \`children\` 不支持 \`JSExpression\` 表达式；请使用 \`Text\` 组件展示文本`

配套事实：`ql()` 的内置映射 `zl = { Text, div, Slot, Template, Img, CanvasRow, ... }` 确实含 `Text` 与 `div`；materials 的 `y` 映射里 54 个 `TinyXxx` 供子节点解析。**`Page` 从来不是物料组件，而是根节点约定名**——渲染器内部把它包成 `componentName:"div"` 的虚拟根，所以「materials 里找不到 Page」恰恰是正常的，不能反推「Page 形态无效」。

**R11 误判清单（本次纠正）**：

| R11 结论 | 正确结论（R12） |
|---|---|
| 「官方 54 个物料无 Page ⇒ Page 只是错误兜底结构，降级为负向对照」 | `Page` 是 `genPrompt` **强制根节点名**，不需要在物料映射里；应为 V1' 正式判据 |
| 「§8 第 4 条 Page/state/children 契约担忧下调」 | 该担忧**完全成立且已实测命中**，`genPrompt` 明文强制，§8 第 4 条已改写 |
| 「`meta.js` snippet 与单组件根同构 ⇒ 格式没写错」 | snippet 是**物料编辑器插入单个组件**的片段，不是 `GenuiRenderer` 顶层 `content` 契约；顶层必须有 `children` |
| 「三图没有一张测到 V1' 成立条件，故 fail 皆非集成问题」 | 对 genui1~3 成立；`genui4/5` 是有效组合且真 fail，已定位并修复 |

#### R12.4 POC 代码改动（只动 `PocGenui.vue`）

| 改动 | 内容 |
|---|---|
| 默认形态互换 | `schemaMode` 默认 `'page'`；`Page 根 + state/methods + children` 成为 **V1' 正式判据**，单组件根降为负向对照 |
| schema 合规 | `PAGE_SCHEMA` 补 `state: {}` / `methods: {}` 且紧跟 `componentName: 'Page'`，贴 `genPrompt` 要求 |
| `skip` 逻辑反转 | `v1SkipReason` 改为 `schemaMode === 'single'` 才跳过；`off` / 流式两条不变 |
| fail 诊断分级 | 检测 `.loading-warp` ⇒ 提示「顶层 schema 缺非空 children，须用 Page 根 + children」；否则提示「检查组件名 / props」 |
| 文案与注释 | 下拉、组合条、顶部依据注释、判据引用（改指 §7 R12）全部同步 |

静态校验：`@vue/compiler-sfc` parse / compileScript / compileTemplate / compileStyle 错误数均 **0**（不等于 `vue-tsc` 类型检查通过）。**未碰主应用、`vite.config.*`、依赖**；`diff --check` 限定路径 exit=0。

#### R12.5 闸口与最小复测

**不回退路线 C**：`poc-report.md` 阶段准入里「V1' 失败 ⇒ 停在阶段 1」针对的是「官方渲染器本身跑不起来」；本轮是**我们喂错 schema**，根因有源码 + 运行时双证且已修复，属于 POC 用例缺陷，不构成路线 F 的能力否决。但**闸口仍不放行 T-19** —— V1' 必须拿到 `pass`。

1. 刷新 `http://localhost:3031/poc-genui.html`，默认应为 `standard` / **Page 根 + children（正式）** / 完整 JSON，组合条绿色「V1' 有效判定条件成立」。
2. 期望渲染区出现按钮（`GenUI 1.4.0 POC 卡片`），V1' = `pass`。回传自检面板 + 渲染区截图。
3. 若仍 fail，看 detail 前缀是 `【停在 loading 占位】` 还是 `【未出卡片】`，连同 `DOM=` 片段回传；前者查 `children` 是否被 DeltaPatcher 剥掉，后者查 `TinyButton` 的 `props.text` 是否落到位。
4. 顺手切一次「单组件根（负向对照）」确认 V1' 变 `skip`、切 `mini` / `plus` 各截图；回 `/` 看 V5'；跑 `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit`。

> **✅ R13 回执（覆盖本段 1~3）**：`genui6.png` 已按上述默认组合复测，渲染区出真实按钮、V1' = `pass` ⇒ 阶段 2 准入放行。第 4 条的 V5' / `vue-tsc` / 补截图仍待人工。详见 §7 R13。


### R13 · genui6 复测通过：V1' = pass，阶段 2 准入放行（2026-11-06 07:32）

用户回传 `apps/web-admin/log/genui6.png`（83 KB / 07:32），附言「看起来正确了」。AI 逐项复核如下。

#### R13.1 截图原文（关键字段转录）

| 项 | 截图内容 |
|---|---|
| URL | `localhost:3031/poc-genui.html` |
| 控制区 | 物料档位 `standard`；schema 形态 `Page 根 + children（genPrompt 强制契约，V1' 正式判据）`；「流式未闭合 (`isJsonComplete=false`)」**未勾选** |
| 组合提示条 | 绿色：`当前组合：standard / Page 根（正式） / 完整 JSON — V1' 有效判定条件成立，请看下方结果` |
| **渲染区** | **出现黑色 primary 按钮 `GenUI 1.4.0 POC 卡片`** |
| **V1' subpath 解析 + 出卡片** | **`pass — 容器已挂载；文本="GenUI 1.4.0 POC 卡片"；子节点=1；DOM="<div data-v-68c3e02f="" data-tag="div" … text="GenUI 1.4.0 POC 卡片" type="primary" …><button class="tiny-button tiny-button--primary" aria-disabled="false" …>`** |
| V2' Vue 单实例 | `Vue 3.5.43；捕获告警 0 条` ⇒ 通过 |
| V3' 3.31/3.32 样式 | 截图可见黑色按钮只出现在渲染区，本页下拉 / 复选框 / 白色按钮未受影响（人工比对项，仍建议确认） |
| V4' 运行时单例 | 控制台捕获 `（暂无）`，无 ThemeProvider 报错 ⇒ POC 内通过 |
| 流式未闭合不白屏 | `idle — 未勾选「流式未闭合」，本项不适用` |
| 物料注入 | `档位 standard，注入组件 54 个` |
| V5' 既有组件回归 | 本页不覆盖，需回主应用 `/` ⇒ **未做** |
| V6' baseURL 不变 | `四档开关尚未接线（T-19），暂不可测` |
| 控制台 / action 日志 | 均 `（暂无）`（本图未点 action 按钮，不构成回传回归；ping/pong 已由 genui1~5 反复验证） |
| 当前 content | `{ "componentName": "Page", "state": {}, "methods": {}, "children": [ { "componentName": "TinyButton", "props": { "text": "GenUI 1.4.0 POC 卡片", "type": "primary" } } ] }` |

**决定性差异**：R12 的 `DOM=` 是 `<div class="loading-warp">…`，R13 换成真实 `<button class="tiny-button tiny-button--primary">` —— 与 `SchemaRenderer.render()` 的 `children?.length` 分支完全对上，说明 R12 的 schema 契约修复**在真实浏览器生效**，不只是 Node 侧推演。

#### R13.2 V1'~V6' 销项

| 判据 | R12 状态 | R13 状态 | 依据 |
|---|---|---|---|
| V1' 出卡片 | 修复待复测 | **通过** | genui6 按钮 + `pass` + `tiny-button--primary` DOM |
| V2' Vue 单实例 | 通过 | **通过** | 3.5.43 / 0 告警 / 控制台暂无 |
| V3' 双版本样式 | 未测 | **截图初判通过，人工项待确认** | 黑色按钮未污染本页控件 |
| V4' 运行时单例 | POC 内通过 | **POC 内通过** | 无报错、卡片可交互 |
| V5' 主应用回归 | 未做 | **未做** | 需用户回 `/` |
| V6' baseURL | 不适用 | **不适用** | 待 T-19 四档接线 |

未覆盖项（如实标注）：`mini` / `plus` 档、`off` 档、流式未闭合、单组件根负向对照在本图均未切换，仍待补截图。

#### R13.3 阶段 2 准入结论（闸口）

- [x] **V1' 拿到 `pass`** ⇒ R12 设置的闸口解除，**放行 T-19~T-21 的代码编写**。
- [x] 「V1' 失败 ⇒ 停在阶段 1 路线 C」⇒ 不适用（R12 已论证是 POC 用例缺陷），本轮由浏览器进一步确认路线 F 可用。
- [ ] V5' 主应用回归、`vue-tsc --noEmit`、build 仍待人工执行；**AI 不代跑、不代判通过**。
- [ ] 四档开关 / prompt 改写 / `ICustomAction` 接线 / 渲染器接进聊天的实现代码**尚未写**；本轮只做 T-21 前两条（§7 R13.5）。

#### R13.4 ⚠️ 新发现的契约冲突：T-21「多块合并为 JSON 数组」与官方渲染器不兼容（需拍板）

准备 T-21 时用官方 `repairJson` + `DeltaPatcher` 实测五种输入（非推测）：

| 输入 | `repairJson` | `pageSchema.children` | 渲染器结果 |
|---|---|---|---|
| 单个 `Page` 根 | `success-parse` | `[TinyButton]` | ✅ 出卡片 |
| **顶层数组** `[Page, Page]` | `success-parse`（值是数组） | **`null`** | ❌ 停在 `.loading-warp` |
| `Page` 根 + `children:[Page, Page]` | `success-parse` | `[Page, Page]` | ⚠️ 子节点是 `Page` 对象，内置映射只认 `Text`/`div`，未实测 |
| 裸 `<schemaJson>{…}</schemaJson>` | `repaired-parse`，DeltaPatcher 报 `unexpected root level changes` | `null` | ❌ 内容被截成 `<schemaJson` |
| 45% 截断 JSON | `repaired-parse` | `[]` | 按设计 loading |

结论：T-21 验收里「同轮连续多块合并为 JSON 数组挂单卡片」若按字面实现，**会直接让卡片消失**（顶层数组 ⇒ `children=null` ⇒ loading 占位，与 R12 踩的是同一个坑）。三个方案请拍板：

| 方案 | 做法 | 优点 | 风险 |
|---|---|---|---|
| **A（推荐）** | 解析层把多块的 `children` **拍平合并进一个 `Page` 根**，仍是一个 schema-card | 单卡片、符合 `genPrompt` 契约、渲染器零改动 | 多块 `state`/`methods` 同名键需合并策略；跨块动作归属变复杂 |
| B | 保持多块为多个 `schema-card`，UI 层挂多张卡片 | 实现最简单、块间互不干扰 | 违背「单轮多 schema 块只挂一张卡片」验收，需改 spec |
| C | 只保留最后一个完整块，其余降级为 markdown | 绝不出 loading | 丢内容 |

AI 建议 **A**：把「合并」理解成**合并 children 而不是包一层数组**，与官方 `content` 契约同向且不触碰渲染器。拍板前 `handleSchema.ts` 已留注释明确不实现数组合并。

#### R13.5 本轮代码改动：T-21 前两条（已落盘）

`apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/handleSchema.ts`（本地二开文件，主链路唯一调用点 `CustomAgentModelProvider.ts:531`）：

| 改动 | 内容 |
|---|---|
| 类型 | `schema-card` 加可选 `complete?: boolean`；省略 = 完整，**向后兼容既有消费方** |
| `<schemaJson>` 标签 | 新增 `TAG_KINDS`，`findNextFlag` → `findNextBlock` 统一返回 `{start, open, close, kind}`；闭合标记按类型区分（围栏 ``` / 闭合标签） |
| 标签剥壳 | `unwrapFence()` 处理「标签内又包一层 ```json 围栏」；**标签本身绝不下传**（裸标签会毁掉 `repairJson`） |
| 流式未闭合 | 开标记出现但找不到闭合 ⇒ `complete=false`，内容仍是半截串，消费方须跳过渲染 |
| 多块合并 | **暂缓**，代码内留实测依据注释，等 §7 R13.4 拍板 |

自检（`esbuild` 转译后在 Node 跑真实函数，8 组用例 + 官方产物交叉验证）：

```
围栏完整   blocks=3 | complete=true  | hasTag=false
标签完整   blocks=3 | complete=true  | hasTag=false
标签内围栏 blocks=1 | complete=true  | hasTag=false
围栏未闭合 blocks=2 | complete=false | hasTag=false
标签未闭合 blocks=2 | complete=false | hasTag=false
双标签混排 blocks=3 | complete=true,true | hasTag=false（当前保持每块独立，未合并）
HTML artifact / 纯 markdown 无回归
官方 repairJson(标签剥离后的 content) = success-parse | children=1
ALL_CASES_OK true
```

另对**该单文件**跑 `tsc --noEmit --strict --skipLibCheck --typeRoots <空目录>` ⇒ **exit=0**（`--typeRoots` 指向空目录是为规避本机 `minimatch` @types 缺失导致的 `TS2688`，与源码无关）。这**不等于全量 `vue-tsc --noEmit` 通过**，后者仍按 §7 R13.6 留人工执行。

复核中还修掉一处类型隐患：`findNextBlock` 初版用闭包给 `let best` 赋值，TS 不追踪闭包副作用可能误判类型；已改回与原 `findNextFlag` 一致的直接赋值写法。

`complete=false` 字段**尚未被渲染层消费**：当前 `uiContent` 只把块数组透传，接线属 T-19 / T-21 后半段。

#### R13.6 下一步（需用户动作）

1. **拍板 §7 R13.4 的多块合并方案**（A/B/C），AI 据此补完 T-21 第三条。
2. 回主应用 `/` 看 V5'；跑 `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit` 并回传日志（本轮改了 `handleSchema.ts` 的类型，需类型检查确认无回归）。
3. 确认 T-19 主链路接线口径（四档开关数据模型 / `finallyBaseURL` P0 / prompt 接入层 / action 通道），AI 再动 `TinyRobotChat.vue` 与 `CustomAgentModelProvider.ts`。
4. build 等接线完成后跑一次（已知 15m41s）。


### R14 · 用户授权自主决策：接线口径定稿（2026-11-06）

> 用户回执原文：「**1）选 A 2）3）4）都看不懂，请你按业界最佳实践决策**」。
> 解读：多块合并按用户选定的 **方案 A**；其余「旧开关值怎么迁移 / 开关会不会改请求地址 / 提示词放哪 / 卡片按钮怎么回话」等实现口径，**由 AI 一次性拍板并直接落地，不再回问用户**。
> 下面每条都用大白话写清「做什么 / 凭什么 / 用户会感觉到什么」，技术细节留给代码与自检。

#### R14.1 七条决策

| # | 决策（一句话） | 具体做法 | 依据 | 用户会感觉到什么 |
|---|---|---|---|---|
| 1 | **多块合成一张卡**（用户选 A） | 同一轮里连续的、完整的 schema 块合并成一个 `Page` 根：把各块的 `children` 拍平，`state`/`methods` 同名键**先出现的赢**并打告警，解析不了或还没写完的块原样保留、不吞内容 | R13 实测：顶层数组 `[Page,Page]` 会让 `children=null` 回到 `.loading-warp`；R12 实测：`Page` 根 + 顶层 `children` 才出卡片（`genPrompt` 强制契约） | 模型一口气给几段界面时，只出一张完整卡片，不会空白、不会丢内容 |
| 2 | **四档默认 `standard`，老设置自动升级** | 新增 `genui-mode.ts`：旧 localStorage 布尔 `false→off`、`true→standard`；读到旧值立刻回写新值；值损坏/隐私模式写失败都静默回落 `standard`，不阻塞界面 | 案例项目 `dsh-genui/src/prompt-mode.ts:2-28` 同款迁移；`genui6.png` 已在 `standard` 档实测出卡片；业界 feature flag 惯例（读时迁移、一次回写、写失败只告警） | 升级后不用重设；默认就是「能出卡片」那一档，想关随时关 |
| 3 | **开关只管提示词，绝不改请求发给谁** | `finallyBaseURL = baseURL` 恒定；`genuiUrl` 保留为配置兼容字段但不再参与切换；`showGenUISwitch` 不再依赖 `genuiUrl`（POC 已证明渲染能力可用） | 功能开关不应改变网络拓扑；项目红线「后端地址唯一真相源 = `runtime-config.ts`」；`design.md` §3.3 把「`finallyBaseURL` 随开关切换」列为 **P0 行为变更** | 打开 GenUI 开关不会把对话请求打到没配置的外部服务，也不会莫名其妙「连不上」 |
| 4 | **提示词加在请求组装层，且必须改写官方措辞** | 用官方 `genPrompt('Vue', 三档 meta, customActions)` 生成片段，**追加**到宿主 system prompt（不覆盖）；过四条精确改写，去掉「只准输出 schemaJson / 总是生成卡片」的最高层指令，补防幻觉与「示例数据」标注；`off` 档完全不追加；`providerOptions` 不再无条件注入 `GENUI_CONFIG`（那是 OpenTiny 托管服务专用参数，普通 OpenAI 兼容端点用不上） | 案例项目 `authoring-prompt.ts:30-44` 与 `research-dsh-genui-official.md` §4.5：不改写会**劫持普通问答**；`genPrompt` 三档 meta 本身就是组件白名单（mini 不含 `TinyTree`、plus 含） | 问「这段代码怎么改」仍得到正常文字回答；只有确实适合做成界面的内容才出卡片 |
| 5 | **卡片按钮 = 替你发下一句话** | 卡片只负责抛出动作；宿主把动作 + 卡片当前状态拼成一条普通用户消息，走既有输入框/发送通道发出，不新开接口、不自造 `[genui-action]` 文本协议 | 案例项目 `research-dsh-genui-official.md` §4.4 的 `ICustomAction → setDraft + submit()` 闭环；事件上抛、单一发送通道是可审计/可重放的通行做法 | 点「提交」「继续」就像自己接着聊了一句，会话历史里看得见、能追溯 |
| 6 | **流式中先显示「卡片生成中…」** | `complete=false` 的块不喂给官方渲染器，先显示轻量占位；写完后一次性渲染 | R11 实测：截断 JSON 经 `repairJson` → `repaired-parse`，`DeltaPatcher` 剥掉 props、`children=[]` ⇒ 渲染器只出被 CSS 隐藏的 loading 占位（一片空白） | 生成过程中不会白屏、不会闪一下空卡片 |
| 7 | **关掉开关，旧卡片照样在** | 渲染器常驻；每张卡带「生成时的档位」快照，切档只影响新卡片；`off` 档用 `standard` 物料兜底渲染历史卡片 | `spec.md` REQ-GENUI-01「关掉仍渲染历史卡片」；不可变渲染（历史消息不随当前设置改变）是聊天产品的通行做法 | 关掉 GenUI 不会让之前生成的卡片凭空消失 |

#### R14.2 实施边界（诚实标注）

- **改动范围**：只动 web-admin 构建图内的 `next-remoter/src` 与工程文档；`next-wxt` 浏览器扩展 sidepanel 仍传旧布尔值，靠 `normalizeGenuiLevel()` 兼容，**本轮不改**（它不进 web-admin 构建图，改了也无法在本轮验证）。
- **不代跑**：build / 全量 `vue-tsc` / 浏览器实测 / git 提交按用户全局约定留给独立 cmd；本轮只做 Node 自检 + 静态语法/单文件类型检查。
- **不回退**：POC V1' 已 `pass`，路线 F 成立；本轮不改变 D1~D4 定稿结论。
- **风险兜底**：官方 SDK 升级若改了四条原句，`adjustAuthoringPrompt` 只告警不抛错（避免一升级就崩），并把「哪条没命中」打到控制台便于定位。

#### R14.3 本轮实现清单（均已落盘）

| 文件 | 改动 |
|---|---|
| `config/genui-mode.ts`（新增） | 四档类型与标签、`normalizeGenuiLevel()`、读时迁移 + 一次回写、写失败静默 |
| `config/genui-actions.ts`（新增） | 动作名与 `customActions` 声明；零运行时依赖，prompt 层与渲染层共用，避免渲染层反向依赖 prompt 生成器 |
| `composable/genui-prompt.ts`（新增） | 官方 `genPrompt('Vue', meta, actions)` + 三档 meta 白名单 + 四条精确改写（针对本机 1.4.0 产物原文）+ 按档缓存 + 未命中告警 |
| `composable/handleSchema.ts` | 方案 A `mergeSchemaBlocks()`：连续完整块 → **单个 `Page` 根**（拍平 children）；`state`/`methods` 同名键 first-wins 并告警；解析失败 / 未闭合 / 空 children 一律不吞内容；新增 `level` / `merged` 字段 |
| `composable/CustomAgentModelProvider.ts` | `finallyBaseURL = baseURL` 恒定（P0）；新增 `getEffectiveSystemPrompt()` 把片段**追加**到宿主 system；`providerOptions` 不再无条件注入 `GENUI_CONFIG`；schema-card 打生成时档位快照 |
| `components/GenUISwitch.vue` | 布尔按钮 → 四档 `<select>`；外层用 `<label>`，避免 `<button>` 内嵌交互控件的非法 HTML |
| `components/GenuiCard.vue`（新增） | POC 验证过的官方 `/renderer` + `/config-provider` + 三档 materials；`complete=false` 显示「卡片生成中…」；`ICustomAction` 只上抛 |
| `components/TinyRobotChat.vue` | `genUiAble` model 兼容旧布尔；`showGenUISwitch` 恒显；注册 `schema-card` 气泡渲染器；`handleGenuiAction()` 走既有 `tr-sender`；切档只持久化、不再重建 LLM 客户端 |

#### R14.4 自检结果（AI 侧只跑 Node / 静态校验，不代跑构建）

| 项目 | 结果 |
|---|---|
| TS 静态转译 | 6 个 TS 文件全部通过（含改动过的 provider / vite config / POC 入口） |
| Vue SFC 编译 | `TinyRobotChat.vue` / `GenUISwitch.vue` / `GenuiCard.vue` / `PocGenui.vue` 的 parse / script / template / style 错误数均 **0** |
| 单文件 strict 类型检查 | `genui-actions.ts` / `genui-mode.ts` / `handleSchema.ts` / `genui-prompt.ts` 的 `tsc --strict --noEmit` **exit=0**（**不等于全量 `vue-tsc`**） |
| 解析层 12 组 Node 用例 | `ALL_CASES_OK true`：单块围栏 / 标签 / 标签内围栏 / 两种未闭合 / **双块连续合并 `merged=2` + children=2 + state first-wins** / 隔文本不合并 / 未闭合尾巴 / 单组件根收编 / 非法 JSON 不吞 / HTML artifact 与纯 markdown 无回归 |
| 官方产物交叉验证 | 合并后 / 单组件根合并 / 标签剥离三份 content 交 `repairJson` 均 `success-parse`、`children` 非空、顶层**不是**数组 ⇒ 不会回 `.loading-warp` |
| 档位迁移 12 项 | 无值→`standard`、旧 `false`→`off` 且回写、旧 `true`→`standard` 且回写、合法新值不重写、裸字符串、损坏值回落、`setItem` 抛错被吞 |
| prompt 实跑 | 四条原句在 1.4.0 `genPrompt` 产物中**全部命中**；三档改写后原句 0 残留、改写句在位；`mini` 不含 `TinyTree`、`plus` 含；三档都含 `continueChat`；`off` 返回空串；按档缓存命中；假文本触发 4 条告警且原文保留 |
| `diff --check` | 限定跟踪文件 **exit=0**；临时自检文件已清理 |

**自检中发现并修掉的一处真问题**：第 3 条改写初版把原句当成新句前缀（「…可以使用Mock数据来完成会话，但必须…」），导致官方那句**无约束的 Mock 许可仍留在 prompt 里**。已改为完全替换的句子，重跑四条改写断言全绿。另有一档位用例把非法字符串 `plain-plus` 误当成合法档位期望 `plus`，是测试用例写错、代码回落 `standard` 的行为正确，已用裸 `plus` 复测通过。

**诚实标注 —— 本轮仍未验证**：全量 `vue-tsc` / build、浏览器 V5' 主应用回归与 V6'（开关切换后 baseURL 不变）、真实 LLM 输出端到端、`ICustomAction` 在真实卡片事件里的 `context` 形态、`JSExpression` 是否走 `eval` / `new Function`（REQ-GENUI-09 安全边界）、`next-wxt` 扩展 sidepanel 的旧布尔回写、git 提交。按用户全局约定，构建与浏览器实测留给独立 cmd。


## 8. 未验证项与风险（诚实标注）

1. **R14 更新**：§7 步骤 0~6 人工执行链已走完；`genui6.png` 确认 **V1' = `pass`** ⇒ 阶段 2 准入放行。**T-19 / T-20 / T-21 实现代码已全部落盘**（四档开关与迁移、官方 prompt 与四条改写、方案 A 多块合并、`complete=false` 消费、渲染器接进气泡、action 闭环、`baseURL` P0 修正），Node / 静态 / 单文件类型自检全绿（§7 R14.4）。**仍未做**：V5' 主应用回归、V6'、全量 `vue-tsc` / build、真实 LLM 输出端到端、git 提交。
2. ~~`tiny-schema-renderer@1.0.0-beta.6` 在 1.4.0 是 devDependency，运行时是否需独立安装由 V1' 判定~~ → **R7 静态销项**：`dist/renderer.js` → `GenuiRenderer-*.js` 的裸依赖仅 `@opentiny/genui-sdk-core` + `vue`，**零** `tiny-schema-renderer`，产物已 bundle，无需补装第 4 个依赖；运行时仍由 V1' 冒烟最终确认。
3. `@opentiny/vue ~3.31.0` 与宿主 `^3.32.0` 同图的全局样式冲突未实测（V3'）。**R7 补充**：pnpm 已确认 `3.31.0` / `3.32.0` 双版本物理隔离，依赖树无冲突；**R13 补充**：`genui6.png` 中黑色 primary 按钮只出现在渲染区、本页控件未被污染 ⇒ 截图初判通过，但 V3' 定义为人工比对项，仍建议用户确认。
4. 官方 `genPrompt` 产出的 schema 与本地 `GENUI_CONFIG` / `handleSchema.ts` 的 low-code 契约（`{componentName:'Page', state, children}` + `JSExpression`）是否一致 —— **R12 已实测命中：`genPrompt` 明文强制「根节点 `componentName` 为 `Page`」+「`state`/`methods` 紧跟其后」+「`children` 必须是顶层数组」，与本地契约同向；POC 首轮用单组件根喂进去正是踩了这条，已改为 `Page` 根（§7 R12.3）。R11 曾把本条「担忧下调」，该判断已推翻。** 仍未验证：`JSExpression` 是否走 `eval` / `new Function`，安全边界（REQ-GENUI-09）仍要求前置过滤；`genPrompt` 在真实 LLM 输出下的完整形态未做端到端实测。
5. ~~四档开关的持久化要兼容旧布尔字段（`next-remoter-genui-enabled`），迁移逻辑待 code 步实现~~ → **R14 销项**：`genui-mode.ts` 已实现读时迁移 + 一次回写 + 损坏值回落 + 写失败静默，12 项 Node 用例通过；`next-wxt` sidepanel 仍传旧布尔，靠 `normalizeGenuiLevel()` 兼容，其回写链路**未在本轮浏览器验证**。
6. shim 的 7 层相对路径已在本机（pnpm workspace 布局：根 `node_modules/.pnpm` 虚拟存储 + `apps/web-admin/node_modules` 软链）验证通过；**R9 步骤 5 全量 build 已在本机复核通过**；换机器 / 换包管理器后仍需重新复核，若改用 npm 扁平布局，7 层锚点须重测。
7. 历史文档里的 `D:\...` 路径（§4 第四类）未清理，不影响构建，后续单独处理。
8. ~~**R13 新增**：T-21「同轮多块合并为 JSON 数组挂单卡片」与官方 1.4.0 `content` 契约冲突…方案 A/B/C 未拍板前不得按字面实现~~ → **R14 销项**：用户选 **方案 A**（拍平 children 进单个 `Page` 根），已实现 `mergeSchemaBlocks()` 并由 12 组 Node 用例 + 官方 `repairJson` 交叉验证；**按字面合并成顶层数组的写法永久禁用**，理由见 §7 R13.4 / R14.1。
9. **R14 新增**：`ICustomAction` 的真实回调 `context` 形态只在 POC 里手动模拟过（`contextKeys=source`），真实卡片事件里是否确实带 `context.state` 未实测；代码已做 `state` / `formData` 双路兜底与空对象降级，不会因缺失而抛错，但「卡片状态随消息回传」的完整性要等浏览器实测。`JSExpression` 是否走 `eval` / `new Function`（REQ-GENUI-09）仍未验证，安全过滤仍待补。

---

## 9. 闸口状态

```
research(定稿) → spec(定稿) → design(定稿) → tasks(定稿) → [code: T-01/T-17 起] → [test]
                                                              ▲
                                                      当前停在这里
R3 = 补充研究（建议层，已由 R4 拍板）
R4 = 定稿层：D1 采纳 / D2 允许 / D3 四档 / D4 方案 B / 无条件吸收生效 /
     版本标识同步已执行 / 硬编码清理已执行
R9 = 人工验证步骤 0~6 全绿（vue-tsc / build / dev）
R10 = code 步首轮：T-18 最小接线 + T-17 POC 入口已落盘
R11 = 首轮 3 张截图复核：解析/单实例/物料/回传通过，
      V1'「出卡片」未测到，判据页已修 skip 语义
R12 = genui4/5 有效组合真 fail ⇒ 根因 = 顶层 schema 缺 children
      ⇒ 只渲染 .loading-warp；已按 genPrompt 改 Page 根 + children
R13 = genui6 复测 V1' = pass（真实 tiny-button DOM）⇒ 阶段 2 准入放行
      ⇒ T-21 前两条已落盘；实测发现「多块合并成数组」契约冲突
R14 = 用户选 A + 授权按业界最佳实践自主决策；
      T-19 / T-20 / T-21 实现代码全部落盘（四档开关 / prompt 四条改写 /
      方案 A 合并 / complete 占位 / 气泡渲染器 / action 闭环 / baseURL P0），
      Node 12+12 组用例、官方 repairJson 交叉验证、strict tsc exit=0
      ▲
当前停在这里：等人工跑全量 vue-tsc / build / 浏览器 V5' + V6' 回归与真实 LLM 出卡验证
```

**下一步**（AI 不代跑构建、不代判通过、不代提交）：
1. 跑 `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit`，回传日志（本轮改了 `ExtractedBlock` 类型与多个新模块）。
2. 打开 `/` 看 **V5'**（既有聊天组件无回归）；切四档开关看 **V6'**（浏览器网络面板确认请求地址始终是配置的 baseURL，不再跳 `genuiUrl`）—— T-19 已接线，这两项现在**可测**，历史小节里「暂不可测」是当时时点记录。
3. 跑一次 `pnpm --filter ./apps/web-admin build`（已知 15m41s），确认新增的官方 subpath import 与 4 个新模块能过生产构建。
4. 浏览器里让模型真出一张卡（`standard` 档），点卡片里的提交类按钮，验证「动作 + 卡片状态 → 下一条 user 消息」闭环；顺带看 `off` 档下历史卡片是否仍渲染。
5. 按 §7 步骤 7 精确提交：本轮 8 个文件 + 4 个新模块 + 工程文档，**不要整目录 `git add src/lib`**（R2 遗留的 26 个 `??` 仍在）。

---

## 附：R4 / R5 / R6 / R7 / R8 各文档生效层索引

| 文档 | 追加章节 | 内容 |
|---|---|---|
| `spec.md` | §9 | 采纳项正式写入 EARS 验收（覆盖 §8 的建议层） |
| `design.md` | §13 | 阶段 2 路线 F（官方 1.4.0）、D4 方案 B、四档开关、版本/硬编码落地（覆盖 §12 的建议层） |
| `tasks.md` | R4 | T-17~T-21 转正、T-22/T-23 已完成、红线修订、人工步骤指向 §7 |
| `research.md` | 附录 D | 版本实测、硬编码实测、Vite 官方依据 |
| `README.md` | 全文重写 | 定稿索引与闸口状态 |
| `final-decision.md` | §7（R5） | 人工 cmd 命令改为上层 monorepo 根目录 pnpm 格式；README / design / tasks / research 的命令口径同步 |
| `final-decision.md` | §7 步骤 0.5（R6） | `ERR_PNPM_PUBLIC_HOIST_PATTERN_DIFF` 根因、pnpm 源码依据、会话级对齐命令、长期根治三选项 |
| `final-decision.md` | §7 步骤 1 实测复核（R7） | 安装日志三方交叉复核、`./renderer` 产物级证据、schema-renderer 待验证项销项、警告定性、步骤 2~6 后续 |
| `tasks.md` | R4.5 修订记录（R7 行） | D2 完成、静态准入判据通过、步骤 2~6 待补记 |
| `final-decision.md` | §7 步骤 3（R8） | `git diff` / `diff --check` 改 `--no-pager` + 限定路径，避免 `less` 分页器假死与全库 947 条既有空白错误 |
| `final-decision.md` | §7 R8 专节 | 步骤 2 依赖树人工侧证据、pager 根因四证、脱困四步、空白错误定性、步骤 4~6 续跑命令 |
| `tasks.md` | R4.5 修订记录（R8 行） | 步骤 2/3 已完成、步骤 4~6 待执行（**R8 时点记录；R9 已完成**） |
| `final-decision.md` | §7 R9 专节 + §8 / §9 | 步骤 4/5/6 人工验证回执、只读痕迹、销项表、**「build/dev 通过 ≠ GenUI 接通」边界**、下一步 A/B |
| `tasks.md` | R4.5 修订记录（R9 行） | 步骤 4/5/6 已完成；T-17 POC、T-18、提交仍待执行 |
| `README.md` | 最近修订 / 状态 / R9 提示 | 人工验证链全绿，code 步仍为当前闸口 |
| `final-decision.md` | §7 R10 专节 | 执行顺序修订、R9 日志补证、代码改动清单、官方包实测依据、人工 POC 验证步骤 |
| `poc-report.md` | 新建（判据回填模板） | V1'~V6' 结果待人工浏览器冒烟后填写 |
| `README.md` / `tasks.md` | R10 状态 / R4.5 修订记录 | code 步进行中，T-17/T-18 首轮交付待验证 |
| `final-decision.md` | §7 R11 专节 | 三图逐图复核、流式空白的运行时实测、判据页 `skip` 修正（**其中 Page / schema 形态两条结论已被 R12 推翻，专节内已加醒目更正注记**） |
| `poc-report.md` | 首轮证据回填 | genui1/2/3 转录、V1'~V6' 销项、待复测项 |
| `PocGenui.vue` | R11 判据修正 | `skip` 语义 / 组合提示条 / 流式独立判据 / `DOM=` 诊断 |
| `README.md` / `tasks.md` | R11 状态 / R4.5 修订记录 | V1' 未测到，等一步有效组合复测 |
| `final-decision.md` | §7 R12 专节 + §8 / §9 | genui4/5 有效组合真 fail、`.loading-warp` 根因、`genPrompt` 强制契约、R11 误判纠正表、POC schema 修复、最小复测 |
| `poc-report.md` | R12 证据追加 | genui4/5 转录、根因实测、schema 契约更正、修订记录 |
| `PocGenui.vue` | R12 形态互换 | 默认改 `Page` 根 + `state/methods/children`；单组件根降负向对照；loading 分支独立诊断 |
| `README.md` / `tasks.md` | R12 状态 / R4.5 修订记录 | 根因已定位并修复，等 V1' = `pass` 复测（**R12 时点记录；R13 已复测通过并放行**） |
| `final-decision.md` | §7 R13 专节 + §8 / §9 | genui6 逐字复核、V1'~V6' 销项、阶段 2 准入放行、五输入 `repairJson` 实测、多块合并 A/B/C 方案、T-21 前两条代码与 8 组自检 |
| `poc-report.md` | R13 第三轮证据回填 | genui6 转录、判据销项、准入结论改「放行」、最小复测清单更新 |
| `handleSchema.ts` | T-21 前两条 | `<schemaJson>` 标签剥离、`complete?: boolean`、未闭合标记；多块合并暂缓并留实测注释 |
| `README.md` / `tasks.md` / `design.md` | R13 状态 / R4.5 / 变更历史 | V1' pass，闸口放行，代码步进行中 |
| `final-decision.md` | §7 R14 专节 + §8 / §9 | 用户授权自主决策的 7 条口径、实现清单、自检结果、闸口与下一步 |
| `config/genui-mode.ts` / `config/genui-actions.ts` | 新增 | 四档持久化与迁移 / 动作声明共享常量 |
| `composable/genui-prompt.ts` | 新增 | 官方 `genPrompt` + 四条改写 + 三档 meta 白名单 + 缓存 |
| `composable/handleSchema.ts` | T-21 方案 A | 多块拍平进单个 `Page` 根、防御性不吞内容 |
| `composable/CustomAgentModelProvider.ts` | T-19 接线 | `baseURL` 恒定、system 追加 prompt、去掉 `GENUI_CONFIG` 无条件注入、档位快照 |
| `components/GenUISwitch.vue` / `GenuiCard.vue` / `TinyRobotChat.vue` | T-19 / T-20 | 四档 UI、气泡渲染器与占位、action 走 sender |
| `README.md` / `tasks.md` / `design.md` / `poc-report.md` | R14 状态 / R4.5 / 变更历史 / 判据 | 实现完成、自检全绿，等人工全量验证 |
