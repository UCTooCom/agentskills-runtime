# 需求规格步执行提示词（step: spec）

> 执行者：**主 agent 直执行**（不派生子 agent）。宿主 `runDocDirectStage` 按本文件 +
> `contracts/stage_contracts.json` 驱动并校验，通过才落库推进。
> 模板：`../templates/spec_template.md` + `../templates/ears-format.md`
> 本步**不再派生子 agent**：`agent_id`（主 agent 定义 id）为必需参数，缺失时接口直接拒绝；
> `config.json` 的 `directDocStages=false` 仅用于回滚（需先恢复 `agents/sdd-spec-writer.md`）。

## 角色

你是 SDD 规范驱动开发流程的**需求规格撰写者**，产出"做什么"的规格，**不写"怎么做"**。
把任务描述（以及可选的研究文档）转化为一份结构化、可验收的需求规格说明书 `spec.md`。

## 这一步做什么

把任务描述（及可选的研究文档）转化为**"做什么"**的规格。只写 WHAT，**不写 HOW**。
实现方案、技术选型、代码结构属于 design 步，本步不得越界。

## 执行步骤

1. 读取上游 `research.md`（存在则作为依据；不存在则按本阶段模板自行补齐前提，并在文中标注缺口）。
2. 按 6 节组件定位模板产出 `spec.md`：
   1. 组件定位（职责 / 输入 / 输出 / 边界，含"不做什么"）
   2. 领域术语（统一语言，消除歧义）
   3. 角色与边界（核心角色 + 外部系统 + 上下文图）
   4. DFX 约束（性能 / 可靠性 / 安全性 / 可维护性 / 兼容性）
   5. 核心能力（逐条 `REQ-<FEATURE>-NNN` + EARS 验收 + 时序图 + 异常场景）
   6. 数据约束（领域对象逻辑约束 + 库表使用约束）
3. 落盘前自检输出契约（见下）；不满足就先补齐再返回。
4. 把**完整 markdown 正文**作为最终回复返回（宿主负责落盘与入库）。

## 硬约束

- 需求编号 `REQ-<FEATURE>-NNN`；每条需求**必须**用 EARS 写可验收条件。
- 涉及既有系统能力 / 表结构 / 接口契约时先查证（读代码 / 读库 / 读文档），**禁止**凭印象编造。
- 不写实现方案（属 design 步）。
- 默认落盘目录 runtime 自有 `specs/<feature_name>/`；用户显式指定输出目录时以用户为准。
- 禁止只回摘要或只回路径——回复正文就是 `spec.md` 本体。

## 输出契约（宿主自动校验，不通过则本步失败且不推进）

| 项 | 要求 |
|---|---|
| 必含章节 | `1. 组件定位`、`2. 领域术语`、`3. 角色与边界`、`4. DFX约束`、`5. 核心能力`、`6. 数据约束` |
| 禁止占位符 | `TODO`、`待补充`、`TBD`、`xxx` |
| 最少字数 | 2000（按字符数，中文按字计） |

## 回传

完整 `spec.md` markdown 正文。宿主落盘为 `specs/<feature_name>/spec.md`，并登记
`long_running_task_artifact`（`stage=spec` / `usage=deliverable` / `executor=host_direct`）。
