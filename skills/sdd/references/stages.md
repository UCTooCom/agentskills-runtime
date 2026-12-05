# 六步与阶段执行

> 由 SKILL.md 按需加载。何时读：需要确认某一步由谁执行、产物是什么、闸口怎么挂、或要跳步续跑时。

## 六步与子 agent 绑定

| 步 | 说明 | 模板 | 执行者 | 是否派生 |
|---|---|---|---|---|
| research | 现状调研与可行性分析（**可选**） | `templates/research-template.md` | `sdd-researcher` | 是（`enable_research=true` 时） |
| spec | 需求规格（6 节组件定位 + EARS 验收） | `templates/spec_template.md` | 主 agent 直执行 | **否**（契约 `contracts/stage_contracts.json`） |
| design | 设计方案（存量对比表 + 实现模型） | `templates/design_template.md` | 主 agent 直执行 | **否**（同上） |
| task | 任务分解（含需求覆盖追踪矩阵） | `templates/tasks-template.md` | 主 agent 直执行 | **否**（同上） |
| code | 编码实现（主 agent 加载编程技能 + SOP） | — | — | **否**（主 agent 直执行） |
| test | 测试验收（一致性 + 缺陷分级 P0-P2） | `templates/test-report-template.md` | `sdd-tester` | 是 |

## 文档步直执行（5 → 2）

spec / design / task 与 code 同属"换说明书"而非"换脑子"，默认由主 agent 直执行：

- **提示词**：`prompts/<stage>.md` 是唯一说明书（角色 + 步骤 + 硬约束 + 输出契约）；
- **契约**：`contracts/stage_contracts.json` 的 `stages.<stage>`，宿主用 `SubAgentContractVerifier.verifyWithContract` 校验，
  **不通过则本步失败、不落盘、不推进**（`verify_errors` 随 error 回传）；
- **审计**：产物 `verification_result` 记 `executor=host_direct`；**不写** `sub_agent_invocations`；
- **上下文隔离**：每次调用 `AgentRuntimeBridge.loadFromDatabase(agent_id)` 造新实例，只传提示词与上游产物路径。

**缺 `agent_id` 与回滚**（三份文档子 agent 声明已删除，正常路径不回退派生）：

| 条件 | 行为 |
|---|---|
| 调用方未传 `agent_id` | **显式失败**：`run-stage` / 显式点名阶段的 `run` 返回 400；异步路径在文档步返回失败并提示 |
| `config.json` 的 `directDocStages=false` | 仅用于**回滚**：必须同时恢复三份 `agents/*.md`，否则派生报"子 agent 未找到" |
| 契约文件缺失 / 非法 | **显式失败**（不降级为仅非空校验） |

## 编码步不派生子 agent

`code` 步由**主 agent**按语言标签加载**编程技能**后按 SOP 自行执行——仓颉加载 `cangjie-coder`、前端加载 `web-coder`（过渡期路由 `fullstack-codegen`）、原生 App 加载 `app-coder`。

理由："换脑子的才派生，换说明书的用技能"——编码不需要换脑子，需要的是确定的 API 依据与工程内既有范式；语言专用子 agent 的边际收益已被"主 agent + 语言技能"覆盖，派生只会带来上下文重建成本。

落地口径（宿主侧 `SddOrchestrationService`）：

- `agents/` 下**没有** code 的声明文件（约定即注册、删文件即下线），`subAgentForStage("code")` 返回空串；
- code 步走 `runHostDirectStage`：加载**主 agent**（`agent_id`，必填）→ 按 `codingSkillChain` 校验编程技能已挂载（全不命中即显式失败，禁止无依据编码）→ `agent.chat` 一轮，SOP 约束全部写进 prompt；
- **不写 `sub_agent_invocations`**（该表只记真派生步）。

## 人在回路闸口

四个 `gate-*`（spec / design / task / code），每点三选项：

- **confirm** —— 接受本步产出，推进下一步；
- **revise** —— 附带修改意见回退本步重做。`round` 递增、`current_stage` **不倒退**；上下文按**新的 `task_id`** 重开，已确认的其它步产物不丢；
- **abandon** —— 终止整个工程，已产出文档保留备查。

两条不设闸口的步：

- **research 不设闸口**：可选步，结论由 spec 步复核；单独设闸会拖慢节奏（宿主 `gateForStage` 同口径）。
- **test 为末步不挂闸口**：报告本身即验收依据，随后进入 `output-result` 聚合。

决策留痕进 `agent_approvals`（`skill_name=sdd`）。

## 指定阶段执行（跳步续跑）

六步是 `depends_on` 串起来的流水线，但**不是必须从头跑**——前几步产物已落盘并确认后，用户可以直接点名某一步开始。典型场景：research / spec / design / tasks 都已完成，用户要求"直接开始编码阶段"。

两种用法（任选其一，参数一致）：

```bash
# 异步（推荐）：建行 → 立即触发一次 → 跑完 code 这一步停在 gate-code 闸口等人决策
POST /api/v1/uctoo/sdd/run
{
  "feature_name": "AgenticSoftwareFactoryHackathon",
  "stage": "code",
  "question": "按 tasks.md 逐个任务完成编码",
  "output_dir": "/abs/.codeartsdoer/specs/AgenticSoftwareFactoryHackathon",
  "agent_id": "<主 agent 定义 id>",          # code 步必填
  "language": "cangjie",
  "auto": false
}

# 同步（跑单步探针）：会阻塞到主 agent 返回，HTTP 直接拿结果
POST /api/v1/uctoo/sdd/run-stage
{ "feature_name": "...", "stage": "code", "output_dir": "...", "agent_id": "...", "language": "cangjie" }
```

三条硬规则：

1. **`stage` 非空 = 只跑这一步就停表**，跑完置 `awaiting_review`，回 `gate-${stage}` 等人决策，不会再自动往下推——想继续得显式再调一次（异步路径）或点闸口确认。
2. **跳步前查上游产物**（`SddOrchestrationService.checkUpstream`）：把 `stage` 的**全部**上游阶段文档（不是只查紧邻上一步）在 `output_dir` 下找一遍，缺件直接 400 拦下，提示里写明该把 `output_dir` 指到哪。确知要跳步缺件的，显式传 `allow_missing_upstream=true`。
   > `output_dir` 必须**传对**：阶段文档不落在 `specs/{feature_name}/` 时就靠它指路，不传会按 runtime 工作目录去找，然后报"找不到 tasks.md"。
3. **`question` 可空**：不传则由 `buildStageQuestion` 自动拼装（读上游产物 + 产物目录引导），与异步路径同口径，不需要调用方手工粘上下文。

`enable_research=false` 时，上游校验会跳过 research（COMPOSITION condition 同款信号）。
