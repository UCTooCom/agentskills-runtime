# SDD 子 agent 5 → 2 迁移方案

> 状态：**Phase 3/4 已完成（技能 1.4.0；宿主待人工编译验证）**——默认直执行；文档步缺 `agent_id` 直接 400；三份文档 agent 声明已删除；`directDocStages=false` 仅作回滚开关（需恢复声明文件）。
> 关联：[review.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/.codeartsdoer/specs/sdd-skills/review.md) §5 / §12、[subagent-strategy.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/skills/sdd/references/subagent-strategy.md)
> 目标：把 `spec` / `design` / `task` 三步从"真派生子 agent"改为主 agent 直执行，只保留 `research` / `test` 两个子 agent。

---

## 0. 一页结论

| 项 | 结论 |
|---|---|
| 目标态 | research、test 真派生；spec、design、task 主 agent 直执行；code 维持直执行 |
| 外部字段 | **不新增、不改名**；`agent_id` 由"仅 code 必填"扩展为"spec/design/task/code 必填" |
| 数据库 | **不变更结构**（遵守铁律 9：复用优先，不新增表/列） |
| 新增资产 | `contracts/stage_contracts.json`（直执行步的输出契约，单一来源） |
| 复用能力 | `SubAgentContractVerifier.verifyWithContract` 做直执行步的产物校验 |
| 切换方式 | 开关 `sdd.directDocStages` + 四期灰度，可一键回滚 |
| 删除时点 | Phase 3 强制直执行后再删 3 份 `agents/*.md`（约定即注册，删文件即下线） |

**为什么必须分阶段**：直接把 `HOST_DIRECT_STAGES` 扩到 spec/design/task 并删 agent 文件，会让所有未传 `agent_id` 的调用立刻失败，且数据库里仍按名派单。必须先补"契约 + 提示词 + 直执行路径 + 兼容回退"，再切换。

---

## 1. 背景与判断依据

review.md 的核心结论：真正需要子 agent 的只有两处——

- **research**：上下文重、可并行、不应污染主线程；
- **test**：评审必须独立，不能由被评审者给自己打分。

`spec` / `design` / `task` 是同模型、同工具、产物已落盘的顺序文档步，属于"换说明书"，不是"换脑子"；这与 code 步已拍板的判据一致。保留 5 个派生只会增加：子 agent 入库同步、契约误判重派、上下文重建、token 与延迟成本。

---

## 2. 现状基线

| 步 | 执行者 | 产物 | 写 `sub_agent_invocations` | 契约来源 | 闸口 | `agent_id` |
|---|---|---|---|---|---|---|
| research | `sdd-researcher` 派生 | `research.md` | 是 | `agents/sdd-researcher.md` | 无 | 非必填 |
| spec | `sdd-spec-writer` 派生 | `spec.md` | 是 | `agents/sdd-spec-writer.md` | `gate-spec` | 非必填 |
| design | `sdd-design-writer` 派生 | `design.md` | 是 | `agents/sdd-design-writer.md` | `gate-design` | 非必填 |
| task | `sdd-task-planner` 派生 | `tasks.md` | 是 | `agents/sdd-task-planner.md` | `gate-task` | 非必填 |
| code | 主 agent 直执行 | 代码产物 | 否 | `prompts/code.md` + 编程技能 | `gate-code` | **必填** |
| test | `sdd-tester` 派生 | `test-report.md` | 是 | `agents/sdd-tester.md` | 无（末步） | 非必填 |

宿主关键点（`src/app/services/bridge/sdd_orchestration_service.cj`）：

- `HOST_DIRECT_STAGES = ["code"]`；
- `subAgentForStage` 对 research/spec/design/task/test 返回子 agent 名，对 code 返回空串；
- `runStage` 先判 `isHostDirectStage`，否则走 `dispatcher.dispatch`；
- `runHostDirectStage` 目前**只服务 code**：强校验 `agent_id` + 编程技能，提示词由 `buildHostDirectPrompt` 拼接。

控制器与执行器**已经支持** `agent_id`：`SddOrchestrationController.runStage/startPipeline` 读取 `agent_id`，`SddOrchestrationExecutor.parseParameters` 写入 `SddParams.agentId`。因此本次不需要新增字段，只需要把"可选"变成"直执行时必填"。

---

## 3. 目标态

| 步 | 执行者 | 契约校验 | 审计 |
|---|---|---|---|
| research | `sdd-researcher` 派生 | 沿用 `agents` 契约 | `sub_agent_invocations` |
| spec | 主 agent 直执行 | `stage_contracts.json` + `SubAgentContractVerifier` | 产物版本 + `agent_tasks.payload.mode=host_direct` |
| design | 主 agent 直执行 | 同上 | 同上 |
| task | 主 agent 直执行 | 同上 | 同上 |
| code | 主 agent 直执行 | 编程技能 + `code-gen-verifier` | 同上（现状） |
| test | `sdd-tester` 派生 | 沿用 `agents` 契约 | `sub_agent_invocations` |

```
改造前：research ─(派生)─ spec ─(派生)─ design ─(派生)─ task ─(直执行)─ code ─(派生)─ test
改造后：research ─(派生)─ spec ─(直执行)─ design ─(直执行)─ task ─(直执行)─ code ─(派生)─ test
```

---

## 4. 设计决策

### D1 切换策略：开关 + 两阶段兼容

| 方案 | 说明 | 评价 |
|---|---|---|
| A. 一次性硬切 | 直接改常量、删 agent | 破坏所有未传 `agent_id` 的调用，不可回滚 |
| B. 开关 + 回退 | `directDocStages=true` 时直执行；为 false 或 `agent_id` 为空时回退派生 | **采用** |
| C. 永久双轨 | 两套都保留 | 维护成本高，Phase 3 后收敛为单轨 |

实现结果：**技能级** `skills/sdd/config.json` 的 `directDocStages`，默认 `true`；置 `false` 即回退派生（不占用 runtime 的 `.env`）。

### D2 直执行步的输出契约放哪

| 方案 | 评价 |
|---|---|
| 继续放在 `agents/*.md` | 删 agent 后契约随之消失，不可行 |
| 塞进 `COMPOSITION.yaml` | 编排契约与输出校验耦合，且 YAML 解析成本高 |
| 新增 `contracts/stage_contracts.json` | **采用**：JSON 可直接复用 `jsonvalue`，与 `SubAgentContractVerifier.parseContract` 同构 |

只放**直执行步**（spec/design/task）；research/test 继续用各自 agent 的 `capabilities.output_contract`，两侧不重叠。

### D3 直执行步的提示词来源

| 方案 | 评价 |
|---|---|
| 在代码里硬编码 SOP | 与 `prompts/*.md` 双写，必然漂移 |
| 运行时读取 `prompts/<stage>.md` | **采用**；读不到时用内置最小 SOP 兜底并告警 |

需要一个"技能资产根目录"解析器，优先级：`SDD_SKILL_ROOT`（可选 OS 环境变量，仅非标准部署时用）→ 宿主工作目录 `skills/sdd/` → 空串（契约缺失则显式失败）。注意 `plugin.yaml.env` 只注入插件子进程，宿主不读。

### D4 上下文隔离

每次直执行都 `AgentRuntimeBridge.instance.loadFromDatabase(agentId)` 造**新实例**，不复用上一次会话/记忆；只把提示词 + 上游产物路径传进去。这样"独立上下文"由实例隔离保证，而不是由进程隔离保证。

### D5 审计与成本

不新增表/列。直执行步在 `agent_tasks.payload` 里记 `mode=host_direct`（已有 `payload` JSON 字段），产物仍写 `long_running_task_artifact`。`sub_agent_invocations` 只记 research/test，与 code 步现状一致。

### D6 闸口口径

按 review §12.3 已对齐：闸口为 spec/design/task/code；research 不设闸口、test 为末步不挂闸口。若产品决定恢复 research 闸口，独立小改 `gateForStage`，不与本方案耦合。

---

## 5. 宿主改造清单

> 全部改动集中在宿主侧；技能进程（`skills/sdd/src`）不需要改。改完须由人工执行 `cjpm build` 验证。

| # | 文件 / 位置 | 改动 | 验收 |
|---|---|---|---|
| H-01 | `SddOrchestrationService.HOST_DIRECT_STAGES` | `["code"]` → `["spec","design","task","code"]` | 常量与 `subAgentForStage` 一致 |
| H-02 | `SddOrchestrationService.subAgentForStage` | spec/design/task 返回 `""` | 未知阶段仍报错，code 仍为空串 |
| H-03 | `SddOrchestrationService.runStage` | 先算 `useDirect`：`isHostDirectStage(stage)` 或（文档步 且 `directDocStages` 且 `agent_id` 非空）；否则派生 | 开关关闭/缺 `agent_id` 时行为与现状一致 |
| H-04 | `runHostDirectStage` | 拆成 `runCodeDirectStage` 与 `runDocDirectStage`；文档步**不校验编程技能** | code 步缺技能仍显式失败；文档步不再要求 cangjie-coder |
| H-05 | `buildHostDirectPrompt` | 保留 code 版本；新增 `buildDocDirectPrompt(stage, ...)`：阶段角色 + `prompts/<stage>.md` 正文 + 模板路径 + 上游产物 + 输出契约 + 回传 JSON 格式 | 生成的 prompt 含模板路径与必填章节 |
| H-06 | 新增 `SddSkillAssets` | 解析技能根目录、读取 `prompts/<stage>.md`、`contracts/stage_contracts.json`；读不到时兜底 + 告警 | 单测覆盖"文件存在 / 不存在"两种 |
| H-07 | 新增 `SddStageContracts` | 解析 JSON 为 `JsonObject`，按 stage 取契约 | 非法 JSON 显式失败，不静默放行 |
| H-08 | `runDocDirectStage` 落盘前 | 调 `SubAgentContractVerifier.verifyWithContract(output, contract)`；失败则本步失败并回传 `verify_errors`，**禁止落库为成功** | 缺少章节时 `success=false`，`sdd_projects` 不推进 |
| H-09 | `persistArtifact` / `advanceStage` 调用点 | 只有校验通过才落库、推进；失败走 `emitStageEnd` 失败分支 | 与派生步"校验通过才采信"同口径 |
| H-10 | `SddOrchestrationExecutor` | 无需改逻辑；确认 `agent_id` 已从 parameters 透传，事件里带 `mode`（可选） | 异步 run 传 `agent_id` 后文档步可直执行 |
| H-11 | `SddOrchestrationController` | Phase 3 起：文档步直执行且缺 `agent_id` 时返回 400，提示"该阶段需主 agent id" | 错误信息可操作 |
| H-12 | 审计 | `agent_tasks.payload` 写 `mode=host_direct`；不写 `sub_agent_invocations` | 可按 mode 统计 |

**不需要改**：数据库 DDL、`sdd_projects` / `sub_agent_invocations` 服务、路由注册、事件通道。

---

## 6. 技能资产改造清单

| # | 文件 | 改动 |
|---|---|---|
| S-01 | `agents/sdd-spec-writer.md` / `sdd-design-writer.md` / `sdd-task-planner.md` | **Phase 3 删除**；角色与硬约束并入对应 `prompts/*.md` |
| S-02 | `prompts/spec.md` / `design.md` / `task.md` | 补"角色 + 输出契约 + 回传 JSON"段，成为直执行的唯一说明书 |
| S-03 | 新增 `contracts/stage_contracts.json` | spec/design/task 的 `required_sections` / `forbidden_placeholders` / `min_chars`，从被删 agent 迁移 |
| S-04 | `SKILL.md` frontmatter `agents` | 5 项 → 2 项（researcher、tester） |
| S-05 | `SKILL.md` 六步一览 / 铁律 3 / 变更记录 | 直执行步改为 spec/design/task/code；说明"文档步由主 agent 按 prompts 直执行" |
| S-06 | `COMPOSITION.yaml` acceptance_criteria | 文档步补"主 agent 直执行 + 契约校验 + `mode=host_direct`" |
| S-07 | `DATA_CONTRACT.yaml` | `agents` 表说明改为"仅 research/test 两个子 agent" |
| S-08 | `scripts/validate_contracts.mjs` | 映射表 5 → 2；同时校验 `contracts/stage_contracts.json` 与模板标题 |
| S-09 | `references/stages.md` / `subagent-strategy.md` / `host-integration.md` | 更新执行者表与迁移状态 |
| S-10 | `OPS.md` / `README.md` | 更新形态说明、排障（文档步缺 `agent_id` 的典型症状） |
| S-11 | `evals/` | 增加"直执行模式"用例：同一提示分别跑直执行/派生，比较产物 |

---

## 7. 接口与兼容性

| 接口 | 阶段 | Phase 1（开关关闭/兼容） | Phase 3（强制直执行） |
|---|---|---|---|
| `POST /sdd/run-stage` | spec/design/task | `agent_id` 为空 → 回退派生 | 缺 `agent_id` → 400 |
| `POST /sdd/run` | spec/design/task | 同上 | 同上 |
| `POST /sdd/start` | 建工程 | 不变 | 不变 |
| `POST /sdd/review` | 闸口 | 不变 | 不变 |
| `GET /sdd/status` | 查询 | 不变 | 不变 |

错误文案建议：

> `stage 'spec' 已切换为主 agent 直执行，请在请求体或调度 parameters 中提供 agent_id（主 agent 定义 id）`

**兼容窗口**：Phase 1–2 保留"缺 `agent_id` 回退派生"，避免存量脚本/前端一次性中断；Phase 3 起关闭回退并删除 agent。

---

## 8. 分阶段实施

### Phase 0 — 契约与资产（不改行为）

- 新增 `contracts/stage_contracts.json`；`validate_contracts.mjs` 扩展为同时校验该文件。
- `prompts/*.md` 补齐角色与回传契约。
- **退出标准**：校验脚本全绿；技能文档口径一致；不涉及宿主编译。

### Phase 1 — 直执行路径（开关默认关闭）

- 实现 H-01 ~ H-09；`directDocStages=false` 时走原派生路径。
- 文档步直执行仅在显式 `directDocStages=true` 且 `agent_id` 非空时启用。
- **退出标准**：开关关闭时回归结果与现状一致；开关打开时单个试点 feature 能产出通过契约的 spec/design/task。
- **回滚**：开关置 false。

### Phase 2 — 灰度与对照

- 选 1 个真实 feature，A/B 对比直执行 vs 派生（token、时长、产物质量、人工评分）。
- **退出标准**：质量不降、成本下降；无"契约误判"卡闸口。
- **回滚**：开关置 false，保留 agent。

### Phase 3 — 切换与删除

- `directDocStages` 默认改 `true`；控制器启用 400 校验。
- 删除 3 份 `agents/*.md`；触发同步使 `agents` 表软删（`source_path` 匹配）。
- **退出标准**：六步全链路跑通；`sub_agent_invocations` 只出现 research/test；`agents` 表只剩 2 个 sdd 子 agent。
- **回滚**：恢复 3 份 agent 文件并置开关 false（需重启/同步）。

### Phase 4 — 清理

- 删除 `subAgentForStage` 中 spec/design/task 分支与回退逻辑（若确认不再需要）。
- 文档、OPS、evals 收敛；可选把 research/test 契约也迁到 `stage_contracts.json`，统一单一来源。

---

## 9. 测试与验收

### 9.1 静态检查

- `node skills/sdd/scripts/validate_contracts.mjs` 全绿（含 stage_contracts）。
- 宿主 `cjpm build` 由人工执行并回传（AI 不编译）。

### 9.2 单测 / 集成矩阵

| 场景 | 期望 |
|---|---|
| code 步缺编程技能 | 显式失败（现状不变） |
| code 步缺 `agent_id` | 显式失败（现状不变） |
| 文档步直执行、`agent_id` 有效 | 产出落盘 + 契约校验通过 + `mode=host_direct` |
| 文档步直执行、`agent_id` 缺失（Phase 1/2） | 回退派生，结果可比 |
| 文档步直执行、`agent_id` 缺失（Phase 3） | 400，提示补 id |
| 文档步输出缺章节 | 本步失败，`verify_errors` 可读，`current_stage` 不推进 |
| 上游产物缺失 | `checkUpstream` 拦截（现状不变） |
| `revise` 重做 | 新 `task_id`，不读上一轮上下文 |
| 契约文件缺失/非法 | 显式失败，不静默放行 |

### 9.3 对照 eval（回答"是否值得"）

| 组 | 配置 | 度量 |
|---|---|---|
| A | 现状 5 派生 | 通过率、token、时长、人工评分 |
| B | 5→2 直执行 | 同上 |
| C | 无技能 | 同上（确认技能本身有效） |

指标口径：契约一次通过率、REQ 覆盖率、P0 缺陷数、总 token、端到端时长。

### 9.4 验收清单

- [ ] 开关关闭时行为与现状完全一致（回归）
- [ ] 开关打开时 spec/design/task 均能直执行并通过契约
- [ ] `sub_agent_invocations` 仅 research/test 有记录
- [ ] `sdd_projects.current_stage` 推进正确，失败不推进
- [ ] 文档步产物仍落 `specs/{feature_name}/`
- [ ] OPS 排障文档覆盖"缺 agent_id"症状
- [ ] 回滚步骤演练通过

---

## 10. 风险与缓解

| 风险 | 影响 | 缓解 |
|---|---|---|
| 存量调用未传 `agent_id` | 文档步失败 | Phase 1–2 回退派生；Phase 3 前完成调用方排查 |
| 直执行提示词与文档漂移 | 产物质量下降 | 提示词只放 `prompts/*.md`，代码只引用；契约脚本校验 |
| 主 agent 上下文污染 | 后一阶段读到前一阶段推理 | 每阶段新实例；只传产物路径与必要摘要 |
| 契约单一来源缺失 | 直执行无校验 | `contracts/stage_contracts.json` + 复用 `SubAgentContractVerifier` |
| 删除 agent 后 DB 残留 | 派单仍命中旧定义 | 走同步机制软删；`SELECT ... WHERE source_path LIKE 'skills/sdd/agents/%'` 核对 |
| 可移植性 | 强依赖宿主 | 直执行本就不依赖 `SubAgentTool`，反而更可移植 |

---

## 11. 回滚方案

1. 配置层：`directDocStages=false`，恢复"文档步派生"；
2. 代码层：如已删除分支，回滚到 Phase 2 提交；
3. 资产层：恢复 3 份 `agents/*.md`，重启或触发 `POST /api/v1/uctoo/sync/all`；
4. 数据层：无 DDL 变更，无需回滚。

---

## 12. 改动面清单

| 层 | 文件数 | 说明 |
|---|---|---|
| 宿主代码 | 2–3 | `sdd_orchestration_service.cj`、新增 2 个辅助模块；控制器仅注释/校验 |
| 技能资产 | 约 10 | 删除 3 个 agent、新增 1 个契约文件、更新 SKILL/COMPOSITION/DATA_CONTRACT/prompts/references/OPS/README |
| 脚本 / eval | 3 | 校验脚本映射、evals 用例 |
| 数据库 | 0 | 不改结构 |

---

## 13. 待决策

1. `directDocStages` 最终默认值（建议 Phase 3 起 `true`）。
2. 是否接受"文档步 `agent_id` 必填"这一语义变更（本方案的前提）。
3. 是否顺带恢复 research 闸口（独立于本方案）。
4. 是否最终推进到 **5 → 0**（连 research/test 也直执行；独立性改用"新会话 + 只读产物"保证）。

---

## 14. 附录：直执行提示词骨架（示意）

```
[SDD 主 agent 直执行阶段：spec] 工程：{feature_name}；产物目录：{output_dir}。
本步不派生子 agent：由你按 skills/sdd/prompts/spec.md 执行。
模板：skills/sdd/templates/spec_template.md
输出契约：必含章节 [...]; 禁止占位符 [...]; 最少字数 N。
上游产物：{research.md 路径或"无"}
回传 JSON：{"artifact_path": "...", "verify_passed": true|false, "mode": "host_direct"}

[本阶段任务]
{question}
```

> 代码签名与常量名以落地时的实际实现为准；`.cj` 改动须按 `cangjie-coder` 四步流程编写，并由人工编译验证。
