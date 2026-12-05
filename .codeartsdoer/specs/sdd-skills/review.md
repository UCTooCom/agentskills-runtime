# SDD 技能评审报告（review.md）

> 评审对象：`apps/agentskills-runtime/skills/sdd`（v1.2.1）
> 评审框架：`apps/agentskills-runtime/skills/skill-creator/SKILL.md`（以该路径的项目副本为准，仅把宿主内置 skill-creator 的作者规范作为交叉校验）
> 附带阅读：`apps/agentskills-runtime/.codeartsdoer/specs/sdd-skills/`（已标记 DEPRECATED 的早期意图原型）
> 评审日期：2026-11-30

---

## 0. 结论摘要（TL;DR）

**总评：有条件通过（2.7 / 5）。** 方法论与产物体系是这套技能最强的地方；最弱的是"实现一致性"和"多 agent 设计"。

**对核心问题的直接回答：不是"必须"派生子 agent，当前 5 个文档步全部真派生属于过度设计。**

- 真正从"独立上下文 + 独立评审"中获益的只有两个：`sdd-tester`（避免自己出题自己打分）和 `sdd-researcher`（上下文重、可并行、不污染主线程）。
- `spec` / `design` / `task` 三步是"换说明书"，不是"换脑子"——这与该技能自己在 code 步已经拍板的判据（[SKILL.md#L180-L188](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L180-L188)）完全一致，只是没有贯彻到底。
- 建议：**5 → 2**（保留 researcher + tester），或 **5 → 0 + 可选严格模式**。判定依据见 §5。

**最严重的 5 个问题：**

| # | 级别 | 问题 | 证据 |
|---|---|---|---|
| 1 | P0 | 两个子 agent 的 `output_contract` 与自带模板对不上，按 OPS 口径会**每轮必判失败 → 重派 → 卡闸口** | [sdd-researcher.md#L48](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-researcher.md#L48) vs [research-template.md#L49](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/templates/research-template.md#L49)；[sdd-design-writer.md#L44-L45](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-design-writer.md#L44-L45) vs [design_template.md#L1-L25](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/templates/design_template.md#L1-L25) |
| 2 | P0 | 5 个文档步全派生，与自身"换脑子的才派生"判据冲突；且把"真派生"写成硬约束，绑死宿主，伤害可移植性 | [SKILL.md#L388](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L388)、[README.md#L11](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/README.md#L11) |
| 3 | P1 | SKILL.md 已 472 行、逼近 500 行上限，且把宿主实现细节（路由/表名/白名单）写进方法论正文 | [SKILL.md#L200-L212](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L200-L212) |
| 4 | P1 | 无 `evals/`、无基准对照、无确定性校验脚本；`scripts/` 是空目录 | [scripts/ 为空](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/scripts) |
| 5 | P1 | 版本三处不一致、相对引用断链、重复段落、死路由声明仍需正文解释"它会 404" | [SKILL.md#L11](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L11) vs [plugin.yaml#L2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/plugin.yaml#L2) vs [COMPOSITION.yaml#L32](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/COMPOSITION.yaml#L32) |

---

## 1. 评审范围与方法

### 1.1 评审对象

| 类别 | 文件 |
|---|---|
| 方法论 | `SKILL.md`、`README.md`、`OPS.md` |
| 编排契约 | `COMPOSITION.yaml`、`DATA_CONTRACT.yaml`、`plugin.yaml` |
| 子 agent 声明 | `agents/*.md`（5 份） |
| 执行提示词 | `prompts/*.md`（6 份） |
| 模板 | `templates/*.md`（9 份） |
| 插件薄壳 | `src/main.cj`、`src/effects.cj` |
| 宿主实现（只读核对） | `src/app/services/bridge/sdd_orchestration_service.cj` |
| 历史原型 | `.codeartsdoer/specs/sdd-skills/{spec,design,tasks}.md` |

### 1.2 采用的 skill-creator 判据

来自 [skill-creator/SKILL.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md)：

1. **渐进披露三层**：元数据（name + description）常驻 → SKILL.md 正文触发后加载（理想 <500 行）→ 打包资源按需加载（[#L298-L321](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L298-L321)）。
2. **description 是唯一触发入口**：写"做什么 + 何时用"，可略微"pushy"，但不塞实现细节（[#L279](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L279)）。
3. **少用堆叠的 MUST**：优先解释"为什么"，避免压迫式全大写约束（[#L351](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L351)、[#L515](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L515)）。
4. **把重复劳动固化成脚本**：多次手写的确定性步骤应进 `scripts/`（[#L517](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L517)）。
5. **必须做 eval 闭环**：测试提示 → 有技能/无技能基线 → benchmark → 人工评审 → 迭代（[#L353-L403](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L353-L403)）。

### 1.3 方法与局限

- 本次做的是**静态证据评审**：逐文件核对结构、契约、模板标题、交叉引用、版本号，并对照宿主实现确认行为。
- **没有跑完整 eval**（子 agent 基线对比、benchmark、eval viewer）：它需要可运行的宿主、PostgreSQL、模型通道与浏览器评审，超出本次评审的可控范围。§8 给出了可直接执行的 eval 方案与度量口径。
- 因此本报告对"质量优劣"的判断以结构证据为主；对"要不要派生"的判断给出**可实证的对照实验设计**，而不是只下结论。

---

## 2. 结构体检

### 2.1 目录解剖

标准 skill 解剖是 `SKILL.md` + 可选 `scripts/ references/ assets/`（[#L287-L296](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L287-L296)）。sdd 的实际形态是：

```
sdd/
├── SKILL.md / README.md / OPS.md
├── COMPOSITION.yaml / DATA_CONTRACT.yaml / plugin.yaml
├── agents/   5 份子 agent 声明
├── prompts/  6 份执行提示词
├── templates/ 9 份模板
├── scripts/  空目录
├── src/      薄壳（main.cj + effects.cj）
└── target/   已提交的编译产物（含 80+ DLL 与 exe）
```

判断：

- `templates/` 与 `prompts/` 起到了"按需加载资源"的作用，**方向正确**。
- `scripts/` 为空，说明"确定性工作脚本化"这一层完全没有落地。
- `target/` 进技能目录是打包异味：`.skill` 打包会把二进制与 DLL 一起吞进去。技能资产与插件发布物应当分离。
- `README.md` 是面向人的参赛说明 + 部署说明，按宿主内置 skill-creator 的作者规范属于"不应放进技能包的人类文档"；按项目版 skill-creator 则属于可接受的打包资源。建议至少把它降级为 `references/`，不要与 SKILL.md 平级争抢入口。

### 2.2 渐进披露

| 层级 | 现状 | 评价 |
|---|---|---|
| 元数据 | description 5 行、含 12 个触发词 + 实现声明 | 触发词丰富是优点；实现声明是噪音（见 §3） |
| 正文 | 472 行，方法论 + 宿主路由 + 数据表 + 16 条铁律 + git SOP | **超载**，且两类内容混住 |
| 资源 | prompts/templates 齐全，但正文没有"何时读哪份"的加载指引 | 有资源、缺导航 |

skill-creator 明确要求"接近 500 行时增加一层层级，并给出清晰的下一步指引"（[#L308](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L308)）。sdd 现在是"把所有东西压进正文"，而不是"正文给导航、细节下放"。

### 2.3 体积与重复

同一套规则至少存在三处副本：

| 规则 | SKILL.md | prompts/*.md | agents/*.md |
|---|---|---|---|
| 六节 spec / EARS | 概述表 | `prompts/spec.md` | `agents/sdd-spec-writer.md` |
| 先盘存量再设计 | 铁律 9 | `prompts/design.md` | `agents/sdd-design-writer.md` |
| 需求覆盖矩阵 | 铁律 15 | `prompts/task.md` | `agents/sdd-task-planner.md` |
| 落盘目录红线 | 铁律 1 | 每份 prompts 都写 | 每份 agents 都写 |

三处副本不是"渐进披露"，是**三份需要同步维护的真相源**。§4 已出现它们不同步的实证。

### 2.4 评分

| 维度 | 分数 | 依据 |
|---|---|---|
| 触发描述 | 4 / 5 | 触发词覆盖好；夹带实现声明、过长 |
| 渐进披露与结构 | 2.5 / 5 | 正文超载、脚本层为空、资源缺导航 |
| 内容一致性与准确性 | 2 / 5 | 两处契约断链、版本三处漂移、断链引用、重复段、死声明 |
| 确定性与可验证性 | 2.5 / 5 | 闸口与产物设计好；校验靠模型、无脚本、无 eval |
| 多 agent 设计合理性 | 2 / 5 | 过度派生、与自身判据冲突、绑死宿主 |
| 可移植性与复用性 | 2 / 5 | 宿主路由/表名/白名单写进正文，与 README 的可移植承诺矛盾 |
| 安全与边界 | 4 / 5 | 闸口、禁止破坏性 git、禁止静默降级，边界清晰 |
| **加权总评** | **2.7 / 5** | 有条件通过 |

---

## 3. 触发与描述

### 3.1 现状

[SKILL.md#L3-L9](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L3-L9) 的 description 里既有"六步流水线"这类做什么，也有一长串触发词，还写了"各文档步由 SDD 专属子 agent 真实派生执行（非主 agent 自扮演）"。

### 3.2 问题

1. **实现声明不该进 description。** 触发描述是路由器唯一看到的文本（[skill-creator#L548](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L548)）。"子 agent 真派生"对"是否该触发"没有帮助，反而在宿主不支持子 agent 时构成错误承诺。
2. **缺少"不该触发"的边界。** 技能里的"大工程拆分""SPECS_INDEX"等词很容易被一般架构讨论误触发。skill-creator 的建议是给近义负例（[#L569-L571](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L569-L571)）。
3. **过长。** 宿主内置作者规范建议单行、目标 200 字符以内；当前远超。

### 3.3 改写建议（可直接替换）

```yaml
description: 规范驱动开发（SDD），把一次功能开发拆成 research（可选）→ spec → design → tasks → code → test 六步，每步先落文档、再人工确认后推进。Use when the user asks to 按规范驱动开发、先写 spec 再写代码、拆分任务后编码、或继续/跳步执行既有 SDD 工程。Do not use for 一句话小改、单纯解释代码或纯文档润色。
```

正文里再解释"子 agent 是否为真派生""宿主路由有哪些"——那些是执行细节，不是触发条件。

---

## 4. 内容一致性（缺陷证据）

### 4.1 契约 ↔ 模板不一致（P0，可直接导致流程卡死）

按 [OPS.md#L98-L111](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/OPS.md#L98-L111) 自己的说明，`output_contract.required_sections` 是**子串包含**判断，且必须与模板标题逐字一致，否则每轮判失败 → 重派 → 卡闸口。逐条核对结果：

| 子 agent | 契约要求 | 模板实际标题 | 结果 |
|---|---|---|---|
| researcher | `推荐方案`（[L48](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-researcher.md#L48)） | `## 四、推荐工程方案`（[L49](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/templates/research-template.md#L49)） | **不匹配**（"推荐工程方案"不含连续子串"推荐方案"） |
| design-writer | `一、需求与存量功能关系分析`、`二、增量设计方案`（[L44-L45](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-design-writer.md#L44-L45)） | 模板只有 `## 文档信息` / `## 1. 设计概述` … `## 10. 附录`（[design_template.md#L1-L25](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/templates/design_template.md#L1-L25)） | **两节都不存在**，0/2 命中 |
| spec-writer | 六节 | `# **1. 组件定位**` … `# **6. 数据约束**` | 命中 |
| task-planner | 六节 | 六节均存在 | 命中 |
| tester | 十节 | 十节均存在（部分为子串命中） | 命中 |

**影响**：research 步每次都会触发"重派 1 次 → 转人工"；design 步合同 0 命中，基本必然卡在 `gate-design` 之前。这不是模型能力问题，是**声明与资产不同步**。

**改法**（二选一，不要同时）：
- 以模板为准修契约：`推荐方案` → `推荐工程方案`；design 契约改为模板真实标题，或删掉 `required_sections` 改走"非空 + 必含关键节"的弱校验；
- 以契约为准修模板：把 `design_template.md` 首两章改成"需求与存量功能关系分析 / 增量设计方案"两段式（与 agent 正文描述一致）。

**根本解**：把这种一致性检查写成 `scripts/validate_contracts.py`，在打包/CI 里跑，而不是靠人读。这正是 skill-creator"重复劳动脚本化"的建议（[#L517](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L517)）。

### 4.2 断链与重复（P1）

| 位置 | 问题 |
|---|---|
| [sdd-spec-writer.md#L70](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-spec-writer.md#L70) | 写"格式见**同目录** `ears-format.md`"，但该文件在 `templates/`，不在 `agents/` |
| [sdd-design-writer.md#L78](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-design-writer.md#L78) | 写"参照**同目录** `design-principles.md`"，同样指向错误目录 |
| [prompts/code.md#L129-L137](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/prompts/code.md#L129-L137) | `## 回传` 段落完整重复了两遍 |

### 4.3 版本漂移（P1）

| 文件 | 声明版本 |
|---|---|
| [SKILL.md#L11](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L11) | `1.2.1`（注释：新增铁律 16） |
| [plugin.yaml#L2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/plugin.yaml#L2) | `1.2.0`（注释：新增铁律 15） |
| [COMPOSITION.yaml#L32](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/COMPOSITION.yaml#L32) | `1.0.0` |

三份契约各自为政，回放时无法判断"这轮跑的是哪版规则"。

### 4.4 死声明仍在（P1）

[plugin.yaml#L54-L63](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/plugin.yaml#L54-L63) 与 [COMPOSITION.yaml#L1-L10](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/COMPOSITION.yaml#L1-L10) 都还在，且 `plugin_route: /api/v1/uctoo/sdd/gen-*` 从未实现；正文又用一整节解释"这些会 404"（[SKILL.md#L200-L212](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L200-L212)）。

**保留一个已知会失败的路由，再写文档解释它为什么失败，是负债而不是资产。** 建议：
- 删掉 `plugin_route` 死字段，`COMPOSITION.yaml` 退化为纯"编排契约"（step / depends_on / condition / acceptance_criteria）；
- 正文只留一张"真实入口"表，不再解释幽灵路由；
- 如果历史原因必须保留，移到 `references/legacy-routes.md` 并明确标注"禁止调用"。

### 4.5 与运行约束冲突（P1）

[SKILL.md#L432-L436](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L432-L436) 的铁律 16 要求"每次 `cjpm build` 正确通过后立即提交"，而 [templates/tasks-template.md#L38](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/templates/tasks-template.md#L38) 写的是"AI 不运行 `cjpm build`；编译由人工执行并回传"。同一套技能对"谁编译"给出相反指令。

建议统一为：**AI 不编译；编译闸口由人工回传的构建结果触发提交**。这样铁律 16 的"提交闸口"保留，但执行主体改为人工。

### 4.6 插件是空壳（P1）

[src/main.cj#L30-L35](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/src/main.cj#L30-L35) 只注册了 `SddEffects`，而 [src/effects.cj#L16-L20](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/src/effects.cj#L16-L20) 是一个 `TODO: 注册资源清理逻辑` 的空效果。`SddHandlers` / `SddSubAgentDispatch` / `SddEventRelay` 全部在注释里。

也就是说：这个 L3 进程插件**当前不承担行为**，真正的编排在宿主 `SddOrchestrationService`（[#L99-L155](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sdd_orchestration_service.cj#L99-L155)）。插件带来的只有构建、进程、白名单三类运维成本。

这不是"不能这样"，而是**要明确它是什么**：如果定位是"资产包 + 宿主适配器"，就不要叫"六步编排插件"；如果要叫编排插件，就把行为补进去。二者只能选一个，否则评审者与使用者都会被误导。

---

## 5. 核心议题：SDD 是否真的需要派生子 agent

### 5.1 先明确"子 agent 到底买到了什么"

| 子 agent 提供的能力 | SDD 场景是否必要 | 能否用非派生手段等价替代 |
|---|---|---|
| 独立上下文窗口 | 部分必要（research 搜证、tester 独立评审） | 能：按阶段重开会话 + 只喂产物文件 |
| 不同模型 / 不同工具 / 不同权限 | 当前不需要（5 个声明全是同一模型、同一组工具） | — |
| 并行执行 | 仅 research 有收益 | 能：并行读目录也可以用宿主工具 |
| 独立审计留痕 | 有价值，但 `sub_agent_invocations` 只是审计手段之一 | 能：用产物版本 + 闸口记录替代 |
| 防止主 agent 自扮演偷工减料 | 有价值 | 真正防线是**产物契约校验 + 独立 tester**，不是 agent 数量 |
| 上下文隔离（防串味） | 有价值 | 能：`task_id` + 只读产物 + 新会话 |

关键结论：**"独立性"的本质是信息边界，不是进程边界。** 只要 tester 只拿到 spec/design/tasks 与产物、不拿到编码过程的推理，它就已经是独立评审者了——是不是另起一个 agent 进程，不影响这个性质。

### 5.2 六步逐项裁决

| 步 | 是否"换脑子" | 是否需要独立上下文 | 是否需要独立评审 | 裁决 |
|---|---|---|---|---|
| research | 是（开放性搜证，上下文重） | 是 | 否 | **保留派生**（可并行、可隔离） |
| spec | 否（同一套产品知识，只是产出物类型变了） | 否（产物在盘上） | 否 | **改为主 agent 直执行** |
| design | 否（同上） | 否 | 否 | **改为主 agent 直执行** |
| task | 否（机械分解 + 覆盖矩阵） | 否 | 否 | **改为主 agent 直执行** |
| code | 否 | 否 | 否 | 已经直执行（本技能自己的结论） |
| test | 否，但**必须独立** | 是（不能带编码者的自我确认） | 是 | **保留派生** |

这与技能自己的判据"换脑子的才派生，换说明书的用技能"（[SKILL.md#L182](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L182)）完全一致——只是 code 步贯彻了，spec/design/task 没有。

### 5.3 成本与失败面（有据可查）

当前"真派生"链路引入的失败面，比它解决的问题更多：

| 失败面 | 证据 |
|---|---|
| 子 agent 未入库 → 五步全报"sub-agent not found" | [OPS.md#L80-L96](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/OPS.md#L80-L96) |
| 契约与模板不一致 → 每轮必失败重派 | [OPS.md#L98-L111](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/OPS.md#L98-L111)（本报告 §4.1 已实证两处） |
| 上下文隔离依赖 `task_id`，恢复错就会串任务 | [DATA_CONTRACT.yaml#L70-L72](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/DATA_CONTRACT.yaml#L70-L72) |
| 超窗口降级 `path_ref` 需要额外状态位 | [DATA_CONTRACT.yaml#L119](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/DATA_CONTRACT.yaml#L119) |
| 5 份 agent 声明 + 5 份 prompt 需双写同步 | 目录结构本身 |
| 每步都是"长文档 + 大模板 + 上下文包"，token 放大明显 | 多智能体研究系统的公开经验：编排型多 agent 的 token 消耗可达单 agent 的数倍 |

技能里也承认了其中一个替代方向：`code` 步不派生、只写 `sub_agent_invocations` 之外的东西，运行良好（[sdd_orchestration_service.cj#L99](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sdd_orchestration_service.cj#L99)）。这本身就是"直执行可行"的现成证据。

### 5.4 可移植性反证

[README.md#L11](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/README.md#L11) 声称："放到其他支持 agentskills 开放标准的智能体中运行，也基本可以通用，大部分 SOP 都可有效。"

但 [SKILL.md#L388](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L388) 的铁律 3 把"文档步必须真派生子 agent"写成不可降级的硬约束，而子 agent 派生能力来自本宿主内建的 `SubAgentTool`（宿主实现见 [OPS.md#L15-L20](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/OPS.md#L15-L20)）。

结论：**在别的宿主上，这条硬约束要么不成立（技能直接失败），要么被静默违反（技能自相矛盾）。** 这与 README 的可移植承诺直接冲突。可移植的做法是把"真派生"降级为**能力探测后的可选严格模式**，默认走"产物 + 独立评审"路径。

### 5.5 三个可选方案

| 方案 | 形态 | 适用 | 代价 |
|---|---|---|---|
| **A（推荐）5 → 2** | 保留 `sdd-researcher`、`sdd-tester` 真派生；spec/design/task 走与 code 相同的 host-direct 路径 | 绝大多数场景；宿主支持子 agent | 需改宿主 `subAgentForStage` + 删 3 份 agent 声明 + 合并 prompt |
| **B 5 → 0** | 全部 host-direct；tester 用"新会话 + 只读产物 + 评审提示词"实现独立性 | 宿主不支持子 agent、或强可移植性要求 | 失去进程级隔离与逐阶段派单账本；审计改用产物版本 + 闸口 |
| **C 保持 5** | 维持现形态 | 合规要求逐阶段独立进程 + 不同模型/权限 | 必须先修 §4.1 契约、去重、补脚本与 eval，否则维护成本持续走高 |

**建议 A**，并把"是否派生"做成入口开关（`strict_subagents: true|false`），默认 `false`（即 spec/design/task 直执行，research/tester 派生）。这样既保住独立性收益，又消除过度派生。

---

## 6. 业界最佳实践对照

| 方案 | 形态 | 与 SDD 的关系 | 启示 |
|---|---|---|---|
| **GitHub Spec Kit** | 单 agent + `/specify` `/plan` `/tasks` `/implement` 命令 + 模板 + 脚本；spec 为唯一真相 | 与 sdd 最接近的公开对标 | **文档驱动不等于 agent 驱动**：阶段推进靠命令与产物，不靠"每步一个写手 agent" |
| **AWS Kiro** | 单 agent，requirements/design/tasks 三文档 + EARS + hooks | 与 sdd 的 EARS、三文档高度同构 | 行业默认实现是"单 agent + 结构化产物 + 人工确认" |
| **BMAD-METHOD** | 角色 persona（分析师/PM/架构师/开发/QA），可多 agent | 与 sdd 的多角色最接近 | 角色化的收益主要在"视角切换"，实现上常用 persona 提示词而非真进程；真多 agent 的协调成本是公认痛点 |
| **Anthropic「Building effective agents」** | 优先最简方案；orchestrator-workers 只用于子任务不可预测时 | 直接适用 | 六步是**可预测的固定流程**，属于 workflow，不是需要动态编排的 agent 系统 |
| **Anthropic 多智能体研究系统经验** | 多 agent 适合广度优先、可并行的研究；不适合强耦合的顺序任务 | 直接适用 | research 适合派生；spec/design/task 是强顺序任务，派生收益低、成本高 |
| **Claude Code subagents** | 子 agent 用于上下文隔离、专用工具、并行；只回传最终结果 | 直接适用 | 判据是"是否需要隔离上下文/专用能力"，不是"是否需要人设" |
| **OpenAI Agents SDK handoffs** | 仅当任务需要不同工具/指令/上下文时才 handoff | 直接适用 | 同模型、同工具、同上下文的阶段切换，不需要 handoff |

### 6.1 启示

1. **固定流程优先用 workflow，不用多 agent。** SDD 六步顺序确定、输入输出确定，属于典型 workflow。
2. **派生子 agent 的两个正当理由**：上下文必须隔离（research）、评审必须独立（tester）。其余场景收益不足以覆盖成本。
3. **多数的"角色分工"可以用提示词 + 产物解决**，不需要进程级派生——这正是 code 步已经验证过的路径。
4. **可移植性来自"能力可选"**：宿主支持就增强，不支持就降级，而不是把宿主能力写成技能硬约束。

---

## 7. 优化建议（按优先级）

### P0 — 不修就会持续产生错误结果

**P0-1 修契约与模板的两处不一致**
- 落点：[sdd-researcher.md#L48](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-researcher.md#L48)、[sdd-design-writer.md#L44-L45](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-design-writer.md#L44-L45)、[design_template.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/templates/design_template.md)
- 改法：`推荐方案` → `推荐工程方案`；design 二选一（改契约或改模板首两章）。
- 验收：`scripts/validate_contracts.py` 全绿（见 P1-2）。

**P0-2 落地子 agent 策略：5 → 2（或 5 → 0），并把"真派生"改为能力可选**
- 落点：`SKILL.md` 铁律 3、`COMPOSITION.yaml`、`sdd_orchestration_service.cj` 的 `subAgentForStage` / `HOST_DIRECT_STAGES`。
- 改法：
  - `HOST_DIRECT_STAGES = ["spec", "design", "task", "code"]`（或含全部六步）；
  - 删除 `agents/sdd-spec-writer.md` / `sdd-design-writer.md` / `sdd-task-planner.md`，把其内容并入对应 `prompts/*.md`（单一真相源）；
  - 铁律 3 改为："宿主具备子 agent 能力时，research/test 走真派生；不具备时走'新会话 + 只读产物 + 独立评审'，并在结果中标注 `mode`，禁止静默声称已派生。"
- 验收：research 与 test 仍写 `sub_agent_invocations`；spec/design/task/code 不写；两种宿主模式下 SOP 均可用。

**P0-3 清死声明、修版本、去重**
- 删除 `plugin_route` 死字段与"幽灵路由"解释段；三处版本统一（建议以 `SKILL.md` 为唯一版本源，其余引用）；
- 修两处"同目录"断链；删 `prompts/code.md` 重复的 `## 回传`；
- 统一"谁编译"的口径（建议：AI 不编译，人工回传后触发提交）。

### P1 — 决定可维护性与可验证性

**P1-1 拆分 SKILL.md（目标 ≤ 300 行）**
- `SKILL.md`：触发边界、六步一览、闸口规则、资源导航（何时读哪份 prompt/template）。
- `references/stages.md`：每步输入/输出/验收细目。
- `references/host-integration.md`：路由、表、白名单、插件形态（从正文下移）。
- `references/large-projects.md`：多子系统拆分（铁律 15 整段）。
- `references/contracts.md`：契约字段与校验口径。
- 效果：正文只留"路由与判据"，细节按需加载，符合渐进披露。

**P1-2 增加 `scripts/`（把确定性工作从模型手里拿走）**
- `validate_contracts.py`：扫描 `agents/*.md` 的 `required_sections` 与 `templates/*.md` 标题，做子串匹配并报告；CI/打包前必跑。
- `scaffold_stage.py`：按 stage 复制模板到 `specs/{feature}/`，替换占位符（省一次模型复制粘贴）。
- `check_specs_index.py`：校验 `SPECS_INDEX.md` 的子系统登记与目录/契约一致。
- 效果：直接消灭 §4.1、§4.2 这类"靠人读才能发现"的问题。

**P1-3 建立 eval 闭环（见 §8）**
- `evals/evals.json` + 有技能/无技能基线 + benchmark；先跑 3 条真实提示，再扩到 10 条。
- 这一步同时能**实证回答"要不要派生"**：把 spec/design/task 的"派生 vs 直执行"做成 A/B 对照。

**P1-4 精简 description**
- 按 §3.3 改写；去掉实现声明；补"不该触发"的边界。

### P2 — 打磨

- 合并三处重复规则，确立"SKILL.md 只写判据、prompts 写步骤、agents 写角色（若保留）"的分工。
- `target/` 移出技能目录或加 `.skillignore`；技能资产与插件发布物分离。
- 空 `scripts/` 目录要么填充（P1-2），要么删除。
- `README.md` 下移到 `references/`，避免与 `SKILL.md` 争抢入口；参赛说明移到仓库根或 docs。
- 处置 `.codeartsdoer/specs/sdd-skills/` 废弃目录（见 §10）。

---

## 8. 建议的 eval 计划（skill-creator 闭环）

### 8.1 `evals/evals.json` 草案

```json
{
  "skill_name": "sdd",
  "evals": [
    {
      "id": 1,
      "prompt": "帮我按 SDD 流程给支付回调接口加幂等，先出方案再写代码",
      "expected_output": "在 specs/pay_callback/ 下产出 spec.md/design.md/tasks.md，spec 用 EARS，tasks 覆盖全部 REQ",
      "files": [],
      "expectations": [
        "spec.md 含 6 个规定章节且验收条件为 EARS 句式",
        "tasks.md 的需求覆盖矩阵覆盖 spec 中每一条 REQ",
        "design.md 首章含存量复用分析",
        "所有产物落在 specs/pay_callback/ 而非 .codeartsdoer/specs/"
      ]
    },
    {
      "id": 2,
      "prompt": "接着 AgenticSoftwareFactoryHackathon 这个 SDD 工程，从任务分解继续",
      "expected_output": "识别已有工程与当前阶段，只跑 task 及后续步骤，缺上游时报错而不是猜",
      "files": [],
      "expectations": [
        "正确读取已有 sdd_projects 记录与已有产物",
        "不重复生成 research/spec/design",
        "缺件时显式报错并提示 output_dir"
      ]
    },
    {
      "id": 3,
      "prompt": "用规范驱动开发把订单模块拆成多个子系统来做",
      "expected_output": "触发大工程拆分：产出 SPECS_INDEX.md + 每个子系统的独立 feature_name 与集成契约",
      "files": [],
      "expectations": [
        "SPECS_INDEX.md 含子系统登记表与依赖 DAG",
        "子系统 feature_name 采用 {主}--{子系统ID} 形式",
        "每个子系统有集成契约且依赖方向无环"
      ]
    }
  ]
}
```

同时准备两条**负例**（用于 description 优化，不放进 evals.json）：`"把这个 ts 函数改成 async"`、`"解释一下这段代码"`——应不触发。

### 8.2 对照实验：回答"要不要派生"

| 组 | 配置 | 度量 |
|---|---|---|
| 基线 A | 现状：5 步真派生 | 通过率、总 token、总时长、人工满意度 |
| 实验 B | spec/design/task 直执行，research/test 派生 | 同上 + 产物质量评分 |
| 基线 C | 完全无技能（直接让模型做） | 同上，用于确认技能本身有效 |

执行方式沿用 skill-creator：同轮并行跑 with-skill / baseline，落 `iteration-N/<eval>/`，用 `generate_review.py` 出评审页，人工打分后再迭代（[skill-creator#L381-L462](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/skill-creator/SKILL.md#L381-L462)）。

### 8.3 验收口径

- **质量**：spec 六节齐全 + EARS 合规率；tasks 的 REQ 覆盖率必须 100%；test-report 缺陷分级齐全。
- **效率**：B 组总 token 与总时长应显著低于 A 组；若质量不降，则"过度派生"得到实证。
- **稳定性**：连续 3 轮无"契约误判 → 重派 → 卡闸口"。

---

## 9. 附录 A：缺陷清单

| ID | 级别 | 位置 | 描述 | 建议 |
|---|---|---|---|---|
| D-01 | P0 | [sdd-researcher.md#L48](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-researcher.md#L48) | 契约 `推荐方案` 与模板 `推荐工程方案` 不匹配 | 改契约或模板 |
| D-02 | P0 | [sdd-design-writer.md#L44-L45](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-design-writer.md#L44-L45) | 契约两节在模板中完全不存在 | 统一模板与契约 |
| D-03 | P0 | [SKILL.md#L388](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md#L388) | "必须真派生"写成硬约束，绑死宿主 | 改为能力可选 |
| D-04 | P1 | [SKILL.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/SKILL.md) | 正文 472 行且宿主细节混入方法论 | 拆分 + references |
| D-05 | P1 | 三处 frontmatter | 版本 1.2.1 / 1.2.0 / 1.0.0 漂移 | 单一版本源 |
| D-06 | P1 | [plugin.yaml#L54-L63](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/plugin.yaml#L54-L63) | 死路由声明仍在 | 删除并下移历史说明 |
| D-07 | P1 | [sdd-spec-writer.md#L70](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-spec-writer.md#L70)、[sdd-design-writer.md#L78](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/agents/sdd-design-writer.md#L78) | "同目录"断链 | 改为 `../templates/...` |
| D-08 | P1 | [prompts/code.md#L129-L137](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/prompts/code.md#L129-L137) | `## 回传` 重复 | 删一段 |
| D-09 | P1 | SKILL.md 铁律 16 与 tasks-template | "谁编译"矛盾 | 统一为人工编译 |
| D-10 | P1 | [src/main.cj#L30-L35](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/src/main.cj#L30-L35)、[effects.cj#L16-L20](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/src/effects.cj#L16-L20) | 插件空壳，与"编排插件"定位不符 | 补行为或改定位 |
| D-11 | P2 | `scripts/` | 空目录 | 填充校验脚本 |
| D-12 | P2 | `target/` | 编译产物随技能目录提交 | 打包排除 |
| D-13 | P2 | 三处规则副本 | SKILL / prompts / agents 三写 | 确立单一真相源 |

---

## 10. 附录 B：原 `specs/sdd-skills` 文档评估

### 10.1 现状

该目录三份文档都在顶部标注 DEPRECATED，说明是 2026-07-26 的早期意图原型、未落地实现（[spec.md#L1-L3](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/.codeartsdoer/specs/sdd-skills/spec.md#L1-L3)）。

### 10.2 与当前实现的差异

| 维度 | 早期原型 | 当前实现 | 评价 |
|---|---|---|---|
| 技能粒度 | `sdd-spec` / `sdd-design` / `sdd-task` / `sdd-test` / `sdd-flow` 五个独立技能 | 一个 `sdd` 技能 + 子 agent + 编排器 | 当前更好：避免技能碎片化 |
| 流程 | spec→design→tasks→code→test | 增加可选 research，共六步 | 当前更完整 |
| 人在回路 | **无闸口** | 五个 `gate-*` | 当前是质变，原型缺关键控制 |
| 编排载体 | 理想稿 schema 的 `COMPOSITION.yaml` | 宿主 `SddOrchestrationService` + 契约 YAML | 当前可运行 |
| 组织映射 | Manager → TeamLeader → Worker 分层 | 平铺阶段流水线 | 当前更贴合"文档驱动"，分层映射是过早的组织化 |

### 10.3 处置建议

1. **保持 DEPRECATED 标记**，但补一行明确指针：当前基线是 `skills/sdd/` 与 `specs/sdd/`，避免读者误入。
2. 若仓库允许，移动到 `docs/archive/sdd-skills-2026-07/`，从 `specs/` 迁出——`specs/` 是"当前工程账本"，不应长期混放废弃原型。
3. **不要据此实现**（原文档已写明），也不要把它当作"业界最佳实践"依据：它缺少调研步与人在回路，且组织映射偏重。

---

## 11. 最终建议（一页版）

1. **先把 P0 修掉**：两处契约断链 + 子 agent 策略（5→2）+ 版本/死声明/断链清理。
2. **把"必须真派生"改成"能力可选"**，默认只对 research 与 tester 派生；这是本报告对核心问题给出的最终答案。
3. **把 SKILL.md 压到 300 行以内**，宿主细节全部下移到 `references/`。
4. **补 `scripts/validate_contracts.py`**，让"契约与模板不一致"在打包前就被机器拦住。
5. **跑一次对照 eval**：现状 vs 5→2 vs 无技能，用数据确认"过度派生"的假设，再决定是否进一步 5→0。

---

## 12. 复核后实施记录（2026-11-30）

### 12.1 已实施

| 缺陷 / 建议 | 状态 | 落点 |
|---|---|---|
| D-01 researcher 契约 `推荐方案` | 已修 → `推荐工程方案` | `agents/sdd-researcher.md` |
| D-02 design 契约两节缺失 | 已修 → `templates/design_template.md` 增加「一、需求与存量功能关系分析」「二、增量设计方案」 | `templates/design_template.md` |
| D-03 "必须真派生"硬约束 | 部分：铁律 3 改为"子 agent 缺失即失败；宿主无子 agent 能力时降级并标注 `mode=host_direct`，禁止假称已派生"；5→2 未实施（见 12.2） | `SKILL.md`、`references/subagent-strategy.md` |
| D-04 SKILL.md 超载 | 已修：472 行 → 211 行，宿主细节/大工程/git SOP 移入 `references/` | `SKILL.md`、`references/` |
| D-05 版本漂移 | 已修：三处统一 `1.3.0` | `SKILL.md`、`plugin.yaml`、`COMPOSITION.yaml` |
| D-06 死路由声明 | 已修：删除 `plugin_route` 与幽灵路由说明 | `COMPOSITION.yaml`、`plugin.yaml` |
| D-07 "同目录"断链 | 已修：改为 `../templates/...` | `agents/sdd-spec-writer.md`、`agents/sdd-design-writer.md` |
| D-08 `## 回传` 重复 | 已修 | `prompts/code.md` |
| D-09 "谁编译"矛盾 | 已修：统一为"AI 不编译，人工回传后触发提交" | `SKILL.md` 铁律 16、`references/git-sop.md` |
| D-11 空 `scripts/` | 已修：新增 `scripts/validate_contracts.mjs`（本机 Python 不可用，改用 Node 23） | `scripts/` |
| D-13 三处规则副本 | 部分：确立 SKILL.md 写判据、prompts 写步骤、agents 写角色的分工；文本去重仍需后续迭代 | 全技能 |
| P1-3 eval | 已建：`evals/evals.json`（3 条任务）+ `evals/trigger_evals.json`（10 条触发/不触发） | `evals/` |

**校验结果**（`node scripts/validate_contracts.mjs`）：2 个真派生 agent 契约 + 3 个直执行阶段契约全部命中，退出码 0。

### 12.2 未实施 / 需人工决策

1. **5 → 2 子 agent**：**已实施（技能 1.4.0，2026-11-30）**——`spec/design/task` 改为 `runDocDirectStage` 主 agent 直执行，契约迁至 `contracts/stage_contracts.json`，`directDocStages` 开关默认 `true`。**Phase 3 已完成**：控制器对文档步缺 `agent_id` 直接 400；异步路径文档步显式失败；三份文档 agent 声明已删除（`agents` 表重启/同步后软删）；`validate_contracts.mjs` 收敛为 2 真派生 + 3 直执行契约。**Phase 4 已完成**：文档/OPS/README/references/evals 口径收敛；`subAgentForStage` 的 spec/design/task 映射与开关回退分支**有意保留**，作为文档化的回滚路径（删除即丧失回滚能力）。**Phase 2（灰度对照）并入最终联调**：待人工编译 + 真实 feature 跑通后补记。方案见 [subagent-5-to-2-plan.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/.codeartsdoer/specs/sdd-skills/subagent-5-to-2-plan.md)。
2. **D-10 插件空壳**：**定位已定（tasks.md v8）**——插件退化为"资产包 + 宿主侧编排"，`src/` 只保留 `main.cj` + `effects.cj` 薄壳；因此不补编排行为，文档已按此口径描述。若后续产品要求"真编排插件"，需另立需求（受限于插件进程无 `host.agent.invoke`）。
3. **D-12 `target/` 打包**：**已解决**——`apps/agentskills-runtime/.gitignore` 第 3 行 `target/` 已覆盖 `skills/sdd/target/`，`git check-ignore` 实测命中，无需再改。

### 12.3 新发现（评审时未覆盖）

`SKILL.md` 原写"五个 gate-*（research/spec/design/task/code）"，但宿主 `SddOrchestrationService.gateForStage` 的实际行为是：research 返回空串（不设闸口）、其余返回 `gate-<stage>`。即 **research 闸口从未生效**，而 `gate-test` 因 test 是末步也不可达。

本次按宿主实际行为修正文档：闸口为 **spec / design / task / code 四个**；research 不设闸口（结论由 spec 复核）、test 为末步不挂闸口。若产品希望保留 research 闸口，需改 `gateForStage`（纯字符串逻辑，改动小）并重新编译宿主。
