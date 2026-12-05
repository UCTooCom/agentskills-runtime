---
name: sdd
description: >
  规范驱动开发（SDD）—— 把一次功能开发固化为 research（可选）→ spec → design → tasks → code → test
  六步流水线，每步产出文档化中间产物并落库可回放，每步之后设人在回路闸口。
  触发词："规范驱动开发"、"SDD"、"按 SDD 流程"、"六步开发"、"先写 spec 再写代码"、
  "继续 SDD"、"接着 SDD 走"、"直接开始编码阶段"、"从任务分解继续"、"SDD 先跳过研究步"、
  "拆分成多个子系统"、"多子系统 SDD"、"子系统目录"、"SPECS_INDEX"、"大工程拆分"。
  不适用于一句话小改、纯代码解释或纯文档润色。
license: MIT
version: "1.4.0"  # 2026-11-30：子 agent 5→2 落地——spec/design/task 改主 agent 直执行（契约校验；文档 agent 声明已删，缺 agent_id 400）
compatibility: >
  需要 runtime 宿主侧能力：L3 进程隔离轨插件宿主（CordisHostManager + host.db 服务代理）、
  子 agent 派生链路（ChangeDetector 同步 skills/*/agents/ + SkillManagementService bundledAgents + SubAgentTool 真派生）、
  宿主 PostgreSQL（七张白名单表）。L3 进程隔离轨插件（mode=process）。
metadata:
  author: UCToo Team
  category: spec-driven-development
  tags: ["sdd", "spec-driven", "multi-agent", "human-in-the-loop", "规范驱动开发"]
allowed-tools: filesystem, cli, skill
# 5 → 2：只保留 research / test 两个真派生步。
# spec / design / task 由主 agent 按 prompts/<stage>.md + contracts/stage_contracts.json 直执行；
# 三份对应 agents/*.md 已于 Phase 3 删除（约定即注册，删文件即下线）。
# 回滚需同时恢复这三份声明并把 config.json 的 directDocStages 置 false。
# code 步无子 agent。
agents:
  - name: sdd-researcher
    role: 研究步执行者
    file: agents/sdd-researcher.md
    stage: research
  - name: sdd-tester
    role: 测试验收与一致性核查
    file: agents/sdd-tester.md
    stage: test
decision-points:
  - id: gate-spec
    when: 需求步产出 spec.md 后
    question: 需求规格是否确认？
    options:
      - id: confirm
        label: 确认
        description: 接受 spec.md，进入 design 步
        tradeoff: 后续设计与任务分解以此为准
      - id: revise
        label: 打回重做
        description: 附加修改意见后重跑 spec 步，round 递增
        tradeoff: 上下文按新 task_id 重开
      - id: abandon
        label: 终止
        description: 终止整个 SDD 工程
        tradeoff: 已产出文档保留
    default: confirm
    recommended: confirm
    timeout_seconds: 600
  - id: gate-design
    when: 设计步产出 design.md 后
    question: 设计方案是否确认？
    options:
      - id: confirm
        label: 确认
        description: 接受 design.md，进入 tasks 步
        tradeoff: 按此设计分解任务
      - id: revise
        label: 打回重做
        description: 附加修改意见后重跑 design 步，round 递增
        tradeoff: 上下文按新 task_id 重开
      - id: abandon
        label: 终止
        description: 终止整个 SDD 工程
        tradeoff: 已产出文档保留
    default: confirm
    recommended: confirm
    timeout_seconds: 600
  - id: gate-task
    when: 任务步产出 tasks.md 后
    question: 任务分解是否确认？
    options:
      - id: confirm
        label: 确认
        description: 接受 tasks.md，进入 code 步
        tradeoff: 按此任务清单编码
      - id: revise
        label: 打回重做
        description: 附加修改意见后重跑 task 步，round 递增
        tradeoff: 上下文按新 task_id 重开
      - id: abandon
        label: 终止
        description: 终止整个 SDD 工程
        tradeoff: 已产出文档保留
    default: confirm
    recommended: confirm
    timeout_seconds: 600
  - id: gate-code
    when: 编码步完成且 code-gen-verifier 通过后
    question: 代码产物是否确认？
    options:
      - id: confirm
        label: 确认
        description: 接受代码产物，进入 test 步
        tradeoff: 进入测试验收
      - id: revise
        label: 打回重做
        description: 附加修改意见后重跑 code 步，round 递增
        tradeoff: 上下文按新 task_id 重开
      - id: abandon
        label: 终止
        description: 终止整个 SDD 工程
        tradeoff: 已产出文档与代码保留
    default: confirm
    recommended: confirm
    timeout_seconds: 600
---

# 规范驱动开发（SDD）

## 概述

本技能把"提需求 → 做设计 → 拆任务 → 写代码 → 跑测试"这件通常一次成型的事，拆成**六步可回放流水线**：

```
research（可选，由 enable_research 决定）
   → spec → design → tasks → code → test
```

每一步都有三个硬约束：

1. **产出必须落盘并入库**：阶段文档正文进 `long_running_task_artifact`（`usage=deliverable`），工程进度进 `sdd_projects`；真派生步的派单留痕进 `sub_agent_invocations`；
2. **默认由主 agent 直执行文档步**：spec / design / task 按 `prompts/<stage>.md` 撰写、按 `contracts/stage_contracts.json` 校验；只有 research（上下文隔离）与 test（独立评审）真派生子 agent；
3. **每步之后有人在回路闸口**：`confirm` / `revise` / `abandon` 三选一；research 不设闸口，test 为末步不挂闸口。

> **工程很大的时候不硬跑一条流水线**：按铁律 15 拆成多个**独立子系统 SDD 工程**，
> 各自走六步、各自验收、再由主工程 `SPECS_INDEX.md` 做目录与组合集成。详见 `references/large-projects.md`。

## 委派触发规则

本技能由 **MainAgent 显式委派**触发，不是自动运行。当用户需求具备"要写完整的功能或模块"、"要求先出方案再动手"、"点名 SDD 或规范驱动开发"任一特征时，走以下路径：

- **路径 A — 显式委派**：直接调用 `sdd` 技能，传 `task_description` + `feature_name` + `enable_research`；
- **路径 B — 编排投递**：宿主侧 `LongTaskApiService.submitTask`（`scheme` 指向本插件）后，由编排器按 `COMPOSITION.yaml` 推进。

## 六步一览

| 步 | 产物 | 模板 | 执行者 | 闸口 |
|---|---|---|---|---|
| research（可选） | `research.md` | `templates/research-template.md` | `sdd-researcher` 派生 | 无 |
| spec | `spec.md` | `templates/spec_template.md` | 主 agent 直执行（契约：`contracts/stage_contracts.json`） | `gate-spec` |
| design | `design.md` | `templates/design_template.md` | 主 agent 直执行（同上） | `gate-design` |
| task | `tasks.md` | `templates/tasks-template.md` | 主 agent 直执行（同上） | `gate-task` |
| code | 代码产物 | — | 主 agent 加载编程技能直执行 | `gate-code` |
| test | `test-report.md` | `templates/test-report-template.md` | `sdd-tester` 派生 | 无（末步） |

文档步直执行口径：`runDocDirectStage` 读取 `prompts/<stage>.md` 构造提示词，产物按
`contracts/stage_contracts.json` 用 `SubAgentContractVerifier.verifyWithContract` 校验，
**不通过则本步失败、不落库、不推进**。`agent_id`（主 agent 定义 id）对 spec/design/task/code
均为必需：缺失时 `run-stage` / 显式点名阶段的 `run` 直接返回 400，异步路径在文档步显式失败。
三份文档子 agent 声明已下线，**不再回退派生**；`directDocStages=false` 仅作回滚开关（需恢复声明文件）。
子 agent 绑定细节、编码步为何不派生、跳步续跑见 `references/stages.md`。

## 人在回路闸口

四个 `gate-*`（spec / design / task / code），每点三选项：

- **confirm** —— 接受本步产出，推进下一步；
- **revise** —— 附带修改意见回退本步重做。`round` 递增、`current_stage` **不倒退**；上下文按**新的 `task_id`** 重开，已确认的其它步产物不丢；
- **abandon** —— 终止整个工程，已产出文档保留备查。

**research 不设闸口**（可选步，结论由 spec 步复核）；**test 为末步不挂闸口**（报告本身即验收依据）。
决策留痕进 `agent_approvals`（`skill_name=sdd`）。

## 资源导航

| 资源 | 何时读 |
|---|---|
| `prompts/<stage>.md` | 执行某一步前，读该步的步骤与硬约束（文档步=直执行唯一说明书） |
| `contracts/stage_contracts.json` | 文档直执行步的输出契约（章节 / 占位符 / 最小字数），宿主按此校验 |
| `config.json` | 技能级配置：`directDocStages`（默认 `true`；置 `false` 仅用于回滚，需同时恢复 `agents/*.md`） |
| `templates/*.md` | 写文档前，复制对应模板 |
| `references/stages.md` | 查六步执行口径、闸口、跳步续跑 |
| `references/host-integration.md` | 调 HTTP 入口、查表/引擎复用、在 runtime / uctoo 内二次开发 |
| `references/large-projects.md` | 判断是否拆分为多子系统 SDD 工程 |
| `references/git-sop.md` | 闸口确认后 / 人工回传编译通过后的提交口径 |
| `references/subagent-strategy.md` | 调整"哪几步真派生"或迁移到其他宿主 |
| `scripts/validate_contracts.mjs` | 打包/提交前校验 2 个真派生 `agents` 契约 + 3 个直执行阶段契约与模板/提示词标题一致 |
| `evals/evals.json` | 用真实提示验证技能是否按预期触发与产出 |

---

## 铁律

1. **阶段文档默认落 runtime 自有 `specs/{feature_name}/`**，禁止落 `.codeartsdoer/specs/`（该目录归属 CodeArts Agent）。
   > **冲突消解（2026-10-02 补充）**：**用户显式指定的输出目录优先于本条铁律。**
   > 当用户在请求里点名了输出路径（例："写到 `.codeartsdoer/specs/AgenticSoftwareFactoryHackathon/`"），
   > 一律以用户指定为准，不要再纠结"这是不是合规目录"，也不要因为目录已存在而改回默认目录。
   > 本条约束的是**无人指定时的默认行为**，不是用来覆盖用户指令的。
2. **研究步 `condition` 只挂入口信号 `${input.enable_research}`**，绝不挂"文件是否已存在"——否则首轮恒跳过。
3. **文档步默认由主 agent 直执行，产物必须先过契约校验**：spec/design/task 按 `prompts/<stage>.md` 撰写，按 `contracts/stage_contracts.json` 校验；校验不过即本步失败（不落库、不推进），禁止把残次品当产物。
   仅 research（上下文隔离）与 test（独立评审）真派生子 agent；派生步缺失子 agent 定义时立即失败并提示，禁止静默降级。
   三份文档子 agent 声明已下线：缺 `agent_id` 时接口直接拒绝（400），**禁止假称已直执行**；
   `directDocStages=false` 仅作回滚开关，启用前须先恢复 `agents/*.md`。
4. **回传结果必须先过契约校验**（REQ-SDD-012-A）再写入 `sub_agent_invocations.output_json`；校验不通过重派 1 次，仍失败转人工闸口，**禁止无限重试**。
5. **每次派单必须落库**（REQ-SDD-012-B）：`duration_ms` + `prompt_tokens` / `completion_tokens` / `total_tokens`；取不到记 0 并在 `error_message` 标 `token_missing`，**禁止估算冒充实测**。
6. **上下文按次隔离**：一律 `SubAgentMode.Isolated` + 显式上下文包；`agent_contexts` 必带 `task_id`；超窗口降级为路径引用时**必须**在 `mode` 字段标 `path_ref`，不得无声切换。
7. **状态不倒退**：`revise` 递增 `round`，`current_stage` 不回到更早阶段。
8. **编码前必须取得确定依据**（工程内既有 import 先例 / 同类实现 / 官方文档技能），查不到须标注缺口请人工确认，**禁止凭印象猜 API**；产物未过 `code-gen-verifier` 不得标记完成。
9. **表/列管理：复用优先，确有必要时允许新建表/列**：默认优先复用既有表与列（含 `payload` / `config` 等 JSON 字段收纳扩展信息），不轻易新增；当且仅当复用明显不成立（语义不可直接复用 / 既有表承载不了新维度 / 跨域或隔离需要独立表）时，才允许新表或新列，并**必须在 spec/design 写明复用不成立的理由**。旧版"白名单额度封顶、禁止新建"约束作废。
   **DB 结构变更后两种方式二选一（2026-10-14 修订）**：① 走确定性代码生成工具（`loaddbinfo` → `crudgen`/`plugingen` → `crudweb`，详见 `references/host-integration.md`）；② **手动补**——但须严格参照生成逻辑把 PO/DAO/Service/Controller/前端**所有位置补全**，不得只改一半：
   ① `loaddbinfo` 先把新结构灌进 `db_info`（后续生成工具都从它读）；
   ② 按"要更新的既有代码是宿主模块还是插件"选工具——宿主 `src/app/` 公共基础设施走 `crudgen`，插件走 `plugingen`（默认 process 轨，需内嵌 sync 轨显式 `--mode sync`）；
   ③ 管理界面走 `crudweb`；
   ④ 生成后补 `sql/incremental/` 增量 DDL + 新增宿主路由的 `permissions` / `role_has_permission` 授权（否则 403）。
10. **插件自完备**：**两个真派生**子 agent 声明（research / test）+ 六份 prompt + 九份模板 + 一份直执行契约（`contracts/stage_contracts.json`）+ 技能级配置（`config.json`）+ 五份 references 全部随插件打包，禁止依赖插件目录之外的路径。
11. **L3 进程 stdout 是 stdio RPC 独占通道**，诊断日志一律走 stderr；推入宿主 SSE 的多行正文必须做单行转义（换行转 `\n`）。
12. **落盘优先于"说清楚"**（2026-10-02 补充，2026-11-30 修订）：任何阶段产物（research / spec / design / tasks）必须真正落盘——派生步在本步之内用 file_write 落盘；直执行步把**完整正文**作为回复返回，由宿主落盘并入库。两条路径都**禁止**只回摘要或只回路径。
13. **跳步必须查上游（2026-10-02 补充）**：显式指定 `stage` 时一律先过 `checkUpstream`，缺件即拦（除非 `allow_missing_upstream=true`）。允许"指定阶段执行"不等于允许"没有任务清单就编码"。
    - 步数预算不足时：先落一份"初稿/未完成"再回复，并在回复里写明还差什么；
    - 工具返回空内容或乱码（中文被替换成 `?`）：**立即上报工具异常**并换路子（如 `withLineNumber=false`、分段读），禁止靠自造脚本反复绕路；
    - 明显超出单次预算的工程改用 `long_running_task` 提交，不要在主对话里硬跑到底。
14. **二次开发底座优先（2026-10-03 补充）**：迭代 runtime / uctoo 时
    **① 规范以 `uctoo-dev-manual` + `docs/uctoo-v4/*.md` 为准**（不在本技能内复述条款）；
    **② 脚手架优先跑内置确定性工具** `loaddbinfo` → `plugingen`（优先做成插件，默认 L3 进程隔离轨 process，需退回宿主内嵌 sync 轨显式加 `--mode sync`）／`crudgen`（仅宿主公共基础设施）／`crudweb`（管理界面），手动补亦可但须严格参照生成逻辑补全五层所有位置；下线走对称的 `pluginuninstall`，禁止手删 `skills/{name}/` 目录（会留库痕迹）；
    **③ 生成物当骨架做最小适配**，不推倒重写；
    **④ 生成后必补** `sql/incremental/` 增量 DDL（新增须先论证复用不成立，见铁律 9）+ 新增宿主路由的 `permissions` / `role_has_permission` 登记（否则 403）。
    规矩落点：`prompts/code.md` 新章、`prompts/task.md` 硬约束、`templates/tasks-template.md` 开发规范段。
15. **大工程拆分为多子系统 SDD 工程（2026-10-03 补充）**：按"**交付面 → 数据/领域 → 技术栈 → 人回路**"优先级切分（禁按文件目录切、禁按实体个数平均分），每个子系统**独立 SDD 工程**、`feature_name = {主}--{子系统ID}`、独立六步与闸口，颗粒度守住「≥3 条可验收任务 且 tasks.md ≤40 条 且 一级子系统 ≤6 个 且 双向接口 <5」；**集成契约先定后动**；拆出的每个子系统必须能独立验收（L1 + L2，L2 为硬档位）；**主工程维护 `specs/{主}/SPECS_INDEX.md`**。
    完整判据、红线、契约四要素与防回退表见 `references/large-projects.md`。
16. **git 版本管理（2026-10-15 补充）**：若用户开发环境 git 可用，把"编译通过"与"测试确认通过"作为提交闸口——**① 人工回传编译通过后立即提交**（AI 不运行 `cjpm build`）；**② 用户确认测试通过的代码及时纳入版本管理**（不拖延、不攒批）。提交信息须绑定 `feature_name` 与当前阶段，便于按闸口回放。
    完整 SOP 见 `references/git-sop.md`。

---

## 变更记录

- **1.4.0（2026-11-30）**：子 agent **5 → 2** 落地——spec/design/task 改为主 agent 直执行（`runDocDirectStage`），输出契约迁到 `contracts/stage_contracts.json` 并复用 `SubAgentContractVerifier.verifyWithContract`；新增技能级开关 `config.json`（`directDocStages`，false 仅用于回滚）；**三份文档 agent 声明已删除**，缺 `agent_id` 时 `run-stage` / 显式点名阶段的 `run` 直接 400；`validate_contracts.mjs` 校验 2 个真派生 agent + 3 个直执行阶段契约。
- **1.3.0（2026-11-30）**：按 `.codeartsdoer/specs/sdd-skills/review.md` 优化——修复 researcher/design 契约与模板不一致；删除 `plugin_route` 死声明；统一版本号；SKILL.md 拆分为 references 分册；新增 `scripts/validate_contracts.mjs` 与 `evals/evals.json`；闸口数与实际行为对齐（research 不设闸口）。
- **1.2.1**：新增铁律 16「git 版本管理 SOP」。
- **1.2.0**：新增铁律 15「大工程拆分」。
