# genui-chat-integration — 工程索引（R4 定稿）

> **web-admin 聊天中实装 GenUI 生成式 UI** 的 SDD 规范驱动开发工程。
> 创建：2026-11-05 ｜ 技能：`apps/agentskills-runtime/skills/sdd` ｜ 输出目录：用户显式指定 `apps/agentskills-runtime/specs/`（铁律 1）
> 最近修订：**2026-11-06 R14 — 用户选 A 并授权按业界最佳实践自主决策；T-19 / T-20 / T-21 实现代码全部落盘，自检全绿，等人工全量验证**
> **状态：research / spec / design / tasks 四阶段已定稿；POC 冒烟通过，code 步实现完成（未跑全量 `vue-tsc` / build / 浏览器回归），test 步待执行**

---

## 一句话

在 web-admin 的「用户 ↔ Agent 聊天」里，用户启用 GenUI 开关后，agent 回复可用生成式 UI 呈现结果并支持界面交互回传；**双阶段落地**：阶段 1 零新增依赖确定可跑，阶段 2 换官方 npm 1.4.0 渲染器。

## ⚠️ 先读定稿决策

**`final-decision.md` 是 R4 的唯一权威源**，包含：D1~D4 决策回执、**D4 隔离形态的业界对标评估（方案 B）**、版本标识同步实测记录、硬编码清理记录、**人工 cmd 命令与步骤（§7）**、风险清单与闸口状态。

冲突时以 `final-decision.md` 为准；R1/R2 初版、R3 建议层原文均保留备查，不重写。

## 文档清单

| 阶段 | 文件 | 状态 | 内容 |
|---|---|---|---|
| **定稿** | **`final-decision.md`** | **权威** | R4 决策与执行手册：D1~D4、版本同步、硬编码清理、人工 cmd |
| research | `research.md` | 定稿 | 现状盘点、版本实测、能力缺口；附录 C 勘误、附录 D R4 实测 |
| research+ | `research-dsh-genui-official.md` | 定稿（事实记录） | 正确 `dsh-genui@0.3.1` 源码精读、npm 1.4.0 三方互证、可移植机制 |
| spec | `spec.md` | 定稿 | 六节规格 + REQ-GENUI-01~12 EARS；§8 建议层、**§9 R4 生效层** |
| design | `design.md` | 定稿 | 路线选型、版本矩阵、接线契约、双阶段、POC 准入；§12 建议层、**§13 R4 生效层** |
| tasks | `tasks.md` | 定稿 | T-01~T-16 主表、**R4 定稿任务层**（T-17~T-21 转正、T-22/T-23 已完成） |
| — | `README.md`（本文件） | — | 索引与闸口状态 |

**R14 已产出**：四档开关与迁移（`config/genui-mode.ts`、`GenUISwitch.vue`）、官方 prompt 与四条改写（`composable/genui-prompt.ts`、`config/genui-actions.ts`）、方案 A 多块合并（`handleSchema.ts`）、气泡渲染器（`components/GenuiCard.vue`）、provider 与聊天页接线（`CustomAgentModelProvider.ts`、`TinyRobotChat.vue`），自检结果见 `final-decision.md` §7 R14.4。**仍未产出**：`test-report.md`（T-16）、全量 `vue-tsc` / build 日志、浏览器 V5' / V6' 回归、git 提交。

## R4 决策回执

| # | 结论 |
|---|---|
| D1 | **采纳官方**：阶段 2 用 npm `@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0` + subpath import，替换手工源码切片（定名**路线 F**） |
| D2 | **允许**新增 3 个 npm 依赖，精确锁 `1.4.0` |
| D3 | 开关升**四档** `off / mini / standard / plus`，兼容旧布尔持久化 |
| D4 | **方案 B：Vite resolve 精确分流 + 同图集成**；不采用自包含 runtime bundle / custom element。理由与业界对标见 `final-decision.md` §2 |
| 无条件吸收 | **开关语义**（prompt-only / 渲染常驻）与**解析层三特性**（双格式、流式未闭合、多块合并）正式生效 |
| 版本标识 | 本地 10 个 genui-sdk 子包 `version` → **1.4.0**（已执行） |
| 硬编码 | 运行态绝对路径清零（已执行） |

## R4 已执行的代码改动（不在文档阶段）

1. `apps/web-admin/src/lib/genui-sdk/packages/**/package.json` 共 **10 个** `version` 同步到 npm 发布线 `1.4.0`；`benchmarks` / `chat-completions` 因 npm 无发布版本保持 `0.0.1`。
2. `src/lib/webmcp-sdk/packages/next-remoter/src/shims/tiny-robot-kit-shim.ts:16` 的硬编码盘符绝对路径 → **7 层相对路径**（已验证解析成功）。
3. `config/vite.config.base.ts:66` 注释去掉仓外私有路径。
4. 复核：运行态源码 / config / scripts 内 `[A-Za-z]:[\\/]UCT` 残留 **0 处**；`.wxt` 生成物已被 `.gitignore` 忽略且未被 git 跟踪，不手改。

> **诚实声明**：版本标识同步只改 `version` 字段，**不代表源码内容升级到 1.4.0**；源码仍对应上游 git HEAD，真正运行的是 npm 正式包。详见 `final-decision.md` §3.3。
> **R12 更新（覆盖 R11）**：`genui4`（mini）与 `genui5`（standard）是**有效组合下的真实 V1' fail**，R11「三处 fail 皆非集成失败」的结论只对 genui1~3 成立。根因已定位：顶层 schema 缺非空 `children` ⇒ `SchemaRenderer` 只输出 `.loading-warp`（被 CSS 隐藏），官方 `genPrompt` 强制「根节点 `componentName` 为 `Page`」+「`state`/`methods` 紧跟其后」+「`children` 必须是顶层数组」。**R11「Page 是负向对照 / 契约担忧下调」两处误判已推翻**。`PocGenui.vue` 默认 schema 已改 `Page` 根 + `state/methods/children`，单组件根降为负向对照，fail 时区分 loading 占位与组件未解析。**R13 覆盖**：`genui6.png` 已确认修复后 `V1' = pass`，阶段 2 准入放行。**仍未执行**：V5' 主应用回归、`vue-tsc` / build、四档开关 / prompt / `ICustomAction` / 渲染器接线、git 提交。
>
> **R13 复测回执**：`log/genui6.png`（07:32）渲染区出现黑色 primary 按钮 `GenUI 1.4.0 POC 卡片`、V1' = `pass`，`DOM=` 从 `.loading-warp` 换成真实 `<button class="tiny-button tiny-button--primary">` ⇒ R12 的 `Page` 根契约修复在浏览器生效。V2' / V4' 通过、V3' 截图初判通过，V5' / V6' 仍待人工。**阶段 2 准入放行 T-19~T-21 代码编写**。同时实测发现 T-21「多块合并为顶层数组」会让卡片消失（`repairJson` 后 `children=null` ⇒ 回到 loading），A/B/C 三方案待拍板，见 `final-decision.md` §7 R13.4。

## 定稿后的阶段路线

- **阶段 1 = 路线 C**：零新增依赖的 Vue 轻量渲染器 + `@opentiny/vue@^3.32.0` 白名单，打通「四档开关 → prompt 注入 → 围栏解析 → 气泡渲染 → action 回传」；不受版本问题影响，**确定可跑**。
- **阶段 2 = 路线 F**（D1）：T-17 POC 通过后换官方 `GenuiRenderer`（npm 1.4.0 subpath），协议层 / `find` 匹配 / 回传 / 开关全不动；由 **D4 方案 B** 的 Vite alias 精确化 + `resolve.dedupe` 接线。
- 取代关系：路线 F 取代 R1 的「路线 B renderer-only 手工切片」；阶段 1 路线 C 不变。R3 曾把官方方案也叫「路线 C」，R4 已消歧。

## 闸口状态

```
research(定稿) → spec(定稿) → design(定稿) → tasks(定稿) → [code: T-01/T-17 起] → [test]
                                                              ▲
                                                      当前停在这里
R3 = 补充研究建议层（已由 R4 拍板覆盖）
R4 = 定稿层
R9 = 人工验证步骤 0~6 全绿
R10 = code 步首轮：alias 精确化 + dedupe + fs.allow + POC 入口（静态语法校验通过）
R11 = 首轮 3 张截图复核：解析/单实例/物料/回传通过，判据页修 skip 语义
R12 = genui4/5 有效组合真 fail ⇒ 根因 = 顶层 schema 缺 children，
      只渲染 .loading-warp ⇒ 已按 genPrompt 改 Page 根 + children
R13 = genui6 复测 V1' = pass ⇒ 阶段 2 准入放行；T-21 前两条已落盘；
      实测发现「多块合并成数组」契约冲突，A/B/C 方案待拍板
R14 = 用户选 A + 授权自主决策；7 条接线口径定稿，
      T-19 / T-20 / T-21 实现代码全部落盘，Node/静态/单文件类型自检全绿
      ▲
当前停在这里：等人工跑全量 vue-tsc / build / 浏览器 V5' + V6' 回归
```

**下一步**：① 跑 `pnpm --filter ./apps/web-admin exec vue-tsc --noEmit` 并回传日志；② 打开 `/` 看 V5'、切四档看 V6'（网络面板确认 baseURL 不变）；③ 跑一次 build（已知 15m41s）；④ 浏览器里让模型真出一张卡、点提交按钮验 action 回传，并确认 `off` 档历史卡片仍在；⑤ 按 `final-decision.md` §7 步骤 7 精确提交。AI 不代跑构建、不代判通过、不代提交。详见 `final-decision.md` §7 R14 / §9。

> **R14 决策摘要（大白话）**：多块卡片合成一张；四档默认「标准」且老设置自动升级；开关只管提示词、绝不改请求地址；官方提示词必须改写才不会劫持普通问答；卡片按钮等于替你发下一句话；生成中先显示占位；关掉开关旧卡片照样在。7 条依据与实现清单见 `final-decision.md` §7 R14。

## 人工 cmd 操作

`final-decision.md` §7（**R5 起为 pnpm workspace 版**）已列出步骤 0~7（环境 → `pnpm --filter ./apps/web-admin add` 装 3 依赖 → `pnpm why` / `.pnpm` 目录核对依赖树 → 静态核对改动 → `pnpm exec vue-tsc` → `pnpm --filter ./apps/web-admin build` → `pnpm --filter ./apps/web-admin dev` + POC 冒烟 → 提交），含每条命令的预期结果与失败处理。**所有命令在仓库根执行，禁止 npm**；三条 pnpm 红线（根执行 / 不用 npm / store 同盘）见 §7 开头。

> **R6 实测补充**：首次执行步骤 1 可能报 `ERR_PNPM_PUBLIC_HOIST_PATTERN_DIFF` —— 现有 `node_modules/.modules.yaml` 记录 `publicHoistPattern: ['*']`，与根 `.npmrc` 的 8 条具体 pattern 不一致。**不要直接按提示跑 `pnpm install`**（会 purge 重建 52 个 workspace 项目）；按 §7「步骤 0.5」在同一 cmd 窗口先 `set npm_config_shamefully_hoist=true` 即可零重建对齐。
>
> **R7 实测复核**：`log/pnpminstall.txt` 显示步骤 0.5 + 步骤 1 成功（`Done in 4m 22.8s`、`+244 -1`），`package.json:40-42` 与 `pnpm-lock.yaml` 已写入 3 个精确 `1.4.0`，`.pnpm` 中 tiny-robot `0.3.3` / `0.5.1` 双版本共存（D4 方案 B 成立）；官方 `./renderer` 产物**零** `tiny-schema-renderer` 裸引用，无需补装第 4 个依赖。**日志仅含这两步，步骤 2~6 待继续执行**；完整证据见 `final-decision.md` §7 R7。
>
> **R8 实测复核**：步骤 2 的 `pnpm why` 人工侧确认 `genui-sdk-vue 1.4.0 → tiny-robot 0.3.3` 与 `next-remoter → 0.5.1` 两条链隔离（D4 方案 B 成立）。步骤 3 的 `git diff --check` **不是卡死**，是 Git 默认 `less` 分页器显示 `(END)` 等按键 —— **按小写 `q` 退出**；`Esc` / `Ctrl+C` 不是退出键。全库 947 条空白错误全部来自既有历史文件（902 条来自 `log/opentiny-update.md`），**不要修复**；本轮改动文件限定复核 `exit=0`。§7 步骤 3 已改为 `--no-pager` + 限定路径。详见 `final-decision.md` §7 R8。
>
> **R9 实测回执**：步骤 4/5/6 人工执行无报错、web 应用启动正常；AI 侧只读复核 `dist/index.html` + `assets/`（1124 文件）时间戳 04:45、`0.0.0.0:3031` LISTEN（PID 28360）、三个依赖仍裸 `1.4.0`、限定路径 15 个 `M`。**R10 补证**：`log/pnpminstall.txt` 05:29 覆盖为 build 尾部 + dev 启动日志（`✓ built in 15m 41s` / `VITE v6.4.4 ready`）；步骤 4 `vue-tsc` 仍无日志。**关键边界：build/dev 通过 ≠ GenUI 已接通**。详见 `final-decision.md` §7 R9 / R10.1。
>
> **R10 code 步首轮**：**执行顺序已修订** —— 三条 genui 字符串 alias 会把官方 subpath 拼成 `index.ts/renderer`，因此 T-18 最小接线必须先做，本轮与 T-17 合并交付。改动 = 删三条 genui alias / `vue-icon`+`vue-theme` 精确正则 / `resolve.dedupe` / `server.fs.allow` 放行根 `node_modules` / 新增 `poc-genui.html` 与 `src/poc-genui/`。官方 materials 自带 `miniMaterials`/`materials`/`plusMaterials` 三套，D3 四档物料侧无需自建。详见 `final-decision.md` §7 R10。
>
> **R11 首轮截图复核（部分结论已被 R12 推翻）**：`log/genui1~3.png` 三图的 `V1' fail` **仅对这三张不是集成失败** —— genui1/2 勾着「流式未闭合」、genui3 在 `off` 档（`v-if` 不挂载）。正向硬证据：容器已挂载 ⇒ subpath 解析成功；`Vue 3.5.43` / 告警 0 条 ⇒ V2' 通过；54 个物料注入、`ICustomAction` ping/pong 成对回传正常。判据页 `skip` 语义与流式独立判据仍然有效；**「Page 形态降为负向对照」是误判，勿再引用**。
>
> **R12 根因定位**：用户补回的 `genui4`（mini / 完整 JSON）与 `genui5`（standard / 完整 JSON）是**有效组合下的真实 V1' fail**。genui5 新增的 `DOM=` 显示 `<div class="loading-warp">` —— `SchemaRenderer.render()` 只按 `pageSchema.children?.length` 决定是否渲染，缺 `children` 就只输出 loading 占位（还被 CSS 隐藏）。官方 `genPrompt` 明文强制「根节点 `componentName` 为 `Page`」「`state`/`methods` 紧跟其后」「`children` 必须是顶层数组」；`Page` 是根节点约定名，渲染器内部包成 `div`，本就不在 54 个物料里。POC 默认 schema 已改为 `Page` 根 + `state/methods/children`，单组件根降为负向对照。**根因是我们喂错 schema，不是官方渲染器能力问题，不回退阶段 1 路线 C**；但 V1' 拿到 `pass` 前仍不进 T-19（**R13 已满足并放行**）。详见 `final-decision.md` §7 R12、`poc-report.md`。
>
> **R13 复测通过与新决策点**：`log/genui6.png` 的 V1' = `pass`，渲染区出真实 `tiny-button--primary` ⇒ 阶段 2 准入放行。本轮落盘 T-21 前两条：`handleSchema.ts` 支持 `<schemaJson>` 标签（在解析层剥壳，裸标签会毁掉官方 `repairJson`）、未闭合围栏/标签打 `complete=false`；8 组 Node 自检 + 官方 `repairJson` 交叉验证通过（`ALL_CASES_OK true`）；单文件 `tsc --strict --noEmit` 亦通过（**不等于全量 `vue-tsc`**）。**第三条「多块合并为 JSON 数组」实测与官方契约冲突**（顶层数组 ⇒ `children=null` ⇒ 回到 loading 占位），A/B/C 三方案待拍板。详见 `final-decision.md` §7 R13。

## 工程红线

- 前端 build / `vue-tsc` / 浏览器实测**由人工在独立 cmd 执行并回传结果**；AI 不在开发工具内跑全量构建，也严禁在此环境跑 `cjpm build`。
- 不新建数据库表 / 列（铁律 9）；不引入 React；不降低 tiny-robot **0.5.1**；不整文件替换 `TinyRobotChat.vue`（含多处本地修复）。
- **R4 修订**：原「0.5.1 shim 与 `vite.config.base.ts` L80-83 保持不动」红线，因用户要求清理硬编码而调整为——shim 的 `STATUS` / `GeneratingStatus` polyfill 逻辑不动、仅把 import 来源改为相对路径；alias 条目由 T-18 精确化。
- 编译绿 / 测试确认通过才按阶段提交（铁律 16）；不提交 `dist/` / 日志 / 构建产物；不 `push`、不 `reset --hard`。
- 涉及 `.cj` 仓颉代码时必须使用 `cangjie-coder` 技能并先检索到确定编码依据。

## 承接的历史决策

- `.codeartsdoer/specs/opentiny_version_sync/spec.md` §0.6 **D5**、§0.7 原则 3、§5.8.5 renderer-only 切片实测
- `.codeartsdoer/specs/webmcp-agent-web-operation/spec.md` **REQ-OP-08 / §8.2**（GenUI 从「只评估」推进到「实装」）
- `specs/multimodal-native-chat/spec.md` L44（不把聊天组件换成 `GenuiChat`）
- `apps/web-admin/log/opentiny-update.md:28-39`（`@opentiny/genui-sdk-*@1.4.0-*` tag）
- Vite 官方 `vite.dev/config/shared-options`（`resolve.alias` 支持 RegExp、顺序优先、`resolve.dedupe`）
