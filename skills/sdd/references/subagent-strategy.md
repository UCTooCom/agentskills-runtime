# 子 agent 策略（何时派生、何时直执行）

> 由 SKILL.md 按需加载。何时读：要调整"哪几步真派生子 agent"、迁移到其他宿主、或评估派生成本时。

## 判据

派生子 agent 只在同时满足以下**至少一条硬理由**时才值得：

1. **上下文必须隔离**（如开放性搜证，结果不应污染主线程）；
2. **评审必须独立**（不能由被评审者给自己打分）；
3. **需要不同模型 / 工具 / 权限**；
4. **可并行且收益大于协调成本**。

"换一种文档""换一个人设"不是理由——那属于提示词与模板的范畴。

## 当前实现（5 → 2 已落地）

| 步 | 当前执行者 | 是否符合判据 |
|---|---|---|
| research | `sdd-researcher` 真派生 | 符合（上下文隔离、可并行） |
| spec | 主 agent 直执行（`prompts/spec.md` + 契约） | 直执行（同模型、同工具、产物已在盘上） |
| design | 主 agent 直执行（`prompts/design.md` + 契约） | 直执行（同上） |
| task | 主 agent 直执行（`prompts/task.md` + 契约） | 直执行（同上） |
| code | 主 agent 直执行（编程技能 + SOP） | 符合（不派生） |
| test | `sdd-tester` 真派生 | 符合（独立评审） |

## 5 → 2：做了什么

- **只保留两个真派生步**：research（上下文隔离）与 test（独立评审）；
- **spec/design/task 改主 agent 直执行**：`runDocDirectStage` 读 `prompts/<stage>.md` 构造提示词，
  产物按 `contracts/stage_contracts.json` 用 `SubAgentContractVerifier.verifyWithContract` 校验，
  不通过即本步失败、不落库、不推进；
- **审计口径**：产物 `verification_result` 记 `executor=host_direct`；`sub_agent_invocations` 只记 research/test；
- **上下文隔离**：每阶段 `loadFromDatabase(agent_id)` 造新实例，只传提示词与上游产物路径。

## 缺 `agent_id` 与回滚

| 条件 | 行为 |
|---|---|
| 调用方未传 `agent_id` | **显式失败**（`run-stage` / 显式点名阶段的 `run` 返回 400；异步路径文档步失败并提示） |
| `config.json` 的 `directDocStages=false` | 仅用于**回滚**：需先恢复三份 `agents/*.md`，否则派生报"子 agent 未找到" |
| 契约文件缺失 / 非法 | 显式失败，不静默放行 |

三份文档 agent 声明（`sdd-spec-writer` / `sdd-design-writer` / `sdd-task-planner`）**已于 Phase 3 删除**，
回滚时从版本库恢复文件，并按同步机制让 `agents` 表记录恢复（`source_path` 匹配）。

## 收益与代价

| 项 | 影响 |
|---|---|
| token / 延迟 | 减少三次子 agent 启动与上下文重建 |
| 失败面 | 少三条"子 agent 未入库 / 契约误判"链路 |
| 可移植性 | 文档步不再依赖宿主 `SubAgentTool` |
| 风险 | 文档步直执行需要 `agent_id`；契约文件必须随插件打包 |

## 不做"假派生"

若宿主不支持子 agent，按"新会话 + 只读产物 + 独立评审提示词"执行 `test`，并在回传 `mode` 字段标注 `host_direct`；**禁止**在未实际派生时声称"已由子 agent 完成"。

完整迁移方案（宿主改造清单、契约单一来源、分批实施、回滚与测试矩阵）见 `.codeartsdoer/specs/sdd-skills/subagent-5-to-2-plan.md`。
