# 需求规格：实验可复现证据链（experiment-ledger）

> 阶段：spec
> 工程：`specs/TEC-AGI-AI4S--experiment-ledger`
> 主工程：`specs/TEC-AGI-AI4S`（feature_name=`TEC-AGI-AI4S--experiment-ledger`）
> 上游：`compute-bridge v1`、`lean-verification v1`（契约草案，见主工程 §3）
> 模板：`skills/sdd/templates/spec_template.md`
> 日期：2026-12-01 · 版本 v1.0 · 状态：草稿（待闸口 confirm）

---

## 1. 组件定位

### 1.1 核心职责

本组件负责把一次科研实验的「参数、环境、数据、代码、随机种子、结论与验证状态」固化为不可变 Run 记录，并提供一键复跑、差异对比与审计导出，实现「可复现」从口号变成可点击的证据。

### 1.2 核心输入

1. 科研技能发起 Run 创建请求：目标描述、参数、数据引用、代码引用、随机种子。
2. `compute-bridge` 回传的 `EnvLock`、`DataProfile`、图表产物引用。
3. `lean-verification` 回传的 `ProofArtifact` 与证明状态。
4. 用户在管理端/GenUI 发起的复跑、差异对比、导出请求。
5. 权限系统提供的调用者身份与可见范围。

### 1.3 核心输出

1. `RunRecord`：完整快照与状态机。
2. `ReplayReport`：复跑一致性结论与逐项差异。
3. `DiffReport`：两次 Run 的参数/环境/数据/结果差异。
4. 导出产物：GenUI 卡片、PDF 报告、LaTeX 源文件。
5. 审计事件：创建、启动、完成、复跑、导出、越权访问。

### 1.4 职责边界

- **不负责**执行计算：执行由 `compute-bridge` 完成，本组件只编排与记录。
- **不负责**证明：证明由 `lean-verification` 完成。
- **不负责**统计数据本身：只保存对数据的引用与画像摘要，不复制原始数据。
- **不负责**报告排版引擎的底层实现：PDF/LaTeX 由本插件内新增的轻量渲染器（输入 `ReportModel`）完成；`doc-helper` 只做摘要与文本预处理，不承担排版。
- **不提供**跨项目数据共享：Run 默认项目内可见。

---

## 2. 领域术语

**Run（实验运行）**
: 一次可复现实验的完整记录单元，包含目标、参数、环境锁、数据引用、代码版本、随机种子、结果与验证状态，创建后核心字段不可变。

**快照（Snapshot）**
: Run 创建时对参数、环境、数据、代码、种子做的不可变记录，是复跑比对的基准。

**复跑（Replay）**
: 按快照重新执行一次实验，并逐项比较与原始 Run 的一致性。

**差异报告（DiffReport）**
: 对两次 Run 在参数、环境、数据、结果、证明状态五个维度上的差异清单，每项标明「一致/不一致/缺失」。

**证据链（Evidence Chain）**
: 从 Run 到执行证据、产物、证明的引用集合，支持按 Run 一键导出第三方可读的审计包。

**降级（Degraded）**
: 当证明或部分产物缺失时，Run 被标记为降级；降级状态必须出现在报告首页，不得隐藏。

---

## 3. 角色与边界

### 3.1 核心角色

科研人员：创建 Run、发起复跑、查看差异、导出报告。
课题负责人：审阅 Run 证据链、确认可复现结论。
审计/评委：只读查看 Run、下载审计包，验证复跑一致性。
平台管理员：配置保留策略、导出模板、可见范围规则。

### 3.2 外部系统

`compute-bridge`：提供执行、EnvLock、DataProfile、图表产物。
`lean-verification`：提供证明状态与证明产物。
`research-skills`：发起点评与评分，消费 Run 证据。
宿主权限系统：身份与行级可见范围。
文档导出能力：PDF/LaTeX 渲染。

### 3.3 交互上下文

```plantuml
@startuml
left to right direction
actor 科研人员
actor 评委
actor 管理员
rectangle "实验可复现证据链" as EL
rectangle "compute-bridge" as CB
rectangle "lean-verification" as LV
rectangle "research-skills" as RS
rectangle "权限系统" as AUTH
rectangle "文档导出" as DOC

科研人员 --> EL : 创建/复跑/导出
评委 --> EL : 只读查看/审计包
管理员 --> EL : 保留策略/模板配置
EL --> CB : 请求执行与产物
EL --> LV : 请求证明产物
EL --> AUTH : 身份与可见范围校验
EL --> DOC : PDF/LaTeX 渲染
RS --> EL : 读取 Run 证据/写评分
@enduml
```

---

## 4. DFX约束

### 4.1 性能

- Run 创建接口 P95 ≤ 200 毫秒（不含执行）。
- 快照序列化后大小 ≤ 1 MB；超出时对参数做截断并保留哈希。
- 复跑从触发到执行启动 ≤ 5 秒。
- PDF 导出 ≤ 30 秒（含 10 张图表）；LaTeX 导出 ≤ 5 秒。

### 4.2 可靠性

- Run 核心字段创建后不可变；任何修改须以「新 Run 指向旧 Run」的方式表达。
- 复跑与原 Run 不一致时，不得把原 Run 标记为失败，只输出差异。
- 导出失败可重试，且重试不得重复扣减配额或产生重复产物记录。

### 4.3 安全性

- 所有读写经权限校验；跨项目访问默认拒绝。
- 报告中的敏感字段（绝对路径、内网地址、密钥样式字符串）必须脱敏。
- 审计事件不可删除；保留期不少于 180 天。

### 4.4 可维护性

- 日志字段：`run_id`、`action`、`operator`、`duration_ms`、`result`。
- 指标：`runs_created`、`runs_degraded`、`replay_total`、`replay_mismatch`、`export_total`、`export_fail`。
- 导出模板以数据文件交付，新增格式不改核心代码。

### 4.5 兼容性

- Run 快照结构版本化（`schemaVersion`）；旧版本记录在新版本系统中必须可读。
- 证明状态缺失时按「未验证」处理，不阻断导出。

---

## 5. 核心能力

### 5.0 需求编号索引（EARS 摘要）

| 编号 | EARS 需求 | 归属小节 |
|---|---|---|
| REQ-EL-001 | When 创建 Run，the system shall 在 200 毫秒内返回 `runId` 并冻结参数/环境/数据/代码/种子五要素。 | 5.1 |
| REQ-EL-002 | The system shall 拒绝修改已创建 Run 的五要素，修改只能通过新建 Run 表达。 | 5.1 |
| REQ-EL-003 | If 五要素任一缺失，then the system shall 拒绝创建并返回缺失字段清单。 | 5.1 |
| REQ-EL-004 | When 发起复跑，the system shall 在 5 秒内启动执行并按快照还原参数与环境。 | 5.2 |
| REQ-EL-005 | When 复跑结束，the system shall 输出逐项一致性结论，不一致项必须可定位。 | 5.2 |
| REQ-EL-006 | If 复跑环境锁与快照不同，then the system shall 拒绝复跑并提示先恢复环境。 | 5.2 |
| REQ-EL-007 | When 请求差异对比，the system shall 在参数/环境/数据/结果/证明五维给出差异清单。 | 5.3 |
| REQ-EL-008 | When 导出 Run 证据，the system shall 产出可第三方复核的审计包并记录审计事件。 | 5.4 |
| REQ-EL-009 | When 导出报告，the system shall 同时支持 GenUI 卡片、PDF、LaTeX 三种形态。 | 5.5 |
| REQ-EL-010 | If Run 为降级状态，then 导出的报告首页 shall 显著标注「未验证/不完整」。 | 5.5 |
| REQ-EL-011 | The system shall 对报告中的绝对路径与敏感字符串脱敏。 | 5.5 |
| REQ-EL-012 | If 调用者无该项目可见权限，then the system shall 返回 403 且记录越权审计。 | 5.6 |

### 5.1 Run 生命周期与快照

#### 5.1.1 业务规则

1. **五要素必填**：参数、环境锁、数据引用、代码版本、随机种子缺一不可。验收条件：缺种子 → 创建失败并列出 `seeds`。
2. **快照不可变**：创建后五要素只读。验收条件：尝试更新参数 → 拒绝并提示新建 Run。
3. **状态机封闭**：`draft → running → succeeded|failed|cancelled`，允许 `degraded` 作为附加标记而非状态。验收条件：任意 Run 状态属于枚举集合。
4. **代码版本可追溯**：`codeCommit` 必须为可解析的提交标识。验收条件：伪造提交 → 创建失败。
5. **禁止项**：禁止在同一 Run 下混入两次独立执行的结果。

#### 5.1.2 交互流程

```plantuml
@startuml
actor 科研人员
participant "research-skills" as RS
participant "证据链" as EL
participant "compute-bridge" as CB
科研人员 -> RS : 提出实验目标
RS -> CB : 取 EnvLock / DataProfile
RS -> EL : run.start(五要素)
EL --> RS : runId + 快照摘要
RS -> CB : 执行
CB --> EL : 产物与状态
EL --> 科研人员 : Run 详情
@enduml
```

#### 5.1.3 异常场景

1. **环境锁缺失**
   a. 触发条件：`compute-bridge` 未返回 EnvLock。
   b. 系统行为：拒绝创建，提示先建立会话。
   c. 用户感知：`missing_env_lock`。
2. **代码版本不可解析**
   a. 触发条件：提交标识格式错误或不存在。
   b. 系统行为：拒绝创建并保留原始输入供修正。
   c. 用户感知：`invalid_code_commit`。
3. **并发重复创建**
   a. 触发条件：同一目标在 5 秒内重复提交。
   b. 系统行为：按幂等键返回首次 `runId`。
   c. 用户感知：返回同一 Run，不产生重复记录。

### 5.2 一键复跑

#### 5.2.1 业务规则

1. **按快照还原**：复跑必须使用原快照的参数、环境锁、数据版本与种子。验收条件：复跑记录中的五要素与原 Run 逐字段一致。
2. **环境不一致即拒绝**：当前环境锁哈希与快照不同时拒绝复跑。验收条件：升级依赖后复跑 → `env_mismatch`。
3. **结果比对必出结论**：复跑结束必须给出「一致/不一致」总判定与逐项明细。验收条件：无结论字段 → 视为缺陷。
4. **禁止项**：禁止复跑时静默替换数据源或种子。

#### 5.2.2 交互流程

```plantuml
@startuml
actor 评委
participant "证据链" as EL
participant "compute-bridge" as CB
participant "lean-verification" as LV
评委 -> EL : 点击复跑
EL -> EL : 校验环境锁
EL -> CB : 按快照执行
CB --> EL : 结果 + 产物
EL -> LV : 重新验证(如原 Run 含证明)
LV --> EL : 证明状态
EL --> 评委 : ReplayReport(一致/不一致 + 明细)
@enduml
```

#### 5.2.3 异常场景

1. **环境不匹配**
   a. 触发条件：依赖版本变化。
   b. 系统行为：拒绝执行，列出差异包。
   c. 用户感知：`env_mismatch` + 差异清单。
2. **数据缺失**
   a. 触发条件：数据路径不可读。
   b. 系统行为：标记 `data_missing`，允许跳过并使用原结果做只读比对。
   c. 用户感知：明示「仅比对，未重算」。
3. **超时**
   a. 触发条件：复跑超过原 Run 耗时 3 倍。
   b. 系统行为：可取消，保留已完成阶段。
   c. 用户感知：部分复跑结果与中断原因。

### 5.3 差异对比

#### 5.3.1 业务规则

1. **五维固定**：参数、环境、数据、结果、证明。验收条件：缺少任一维度 → 视为实现缺陷。
2. **差异可定位**：每项差异必须给出字段路径、旧值、新值。验收条件：随机抽 3 项核对 → 路径与值正确。
3. **只读**：对比不得修改任何 Run。验收条件：对比前后 Run 哈希不变。

#### 5.3.2 交互流程

```plantuml
@startuml
actor 课题负责人
participant "证据链" as EL
课题负责人 -> EL : 选择 Run A 与 Run B
EL -> EL : 五维比对
EL --> 课题负责人 : DiffReport(路径/旧值/新值/判定)
@enduml
```

#### 5.3.3 异常场景

1. **跨项目对比**
   a. 触发条件：两个 Run 不属于同一项目。
   b. 系统行为：拒绝并说明原因。
   c. 用户感知：`cross_project_denied`。
2. **记录缺失**
   a. 触发条件：Run B 已被清理。
   b. 系统行为：仅输出 Run A 摘要并提示。
   c. 用户感知：`run_not_found`。

### 5.4 证据链查询与审计导出

#### 5.4.1 业务规则

1. **一键审计包**：审计包必须包含 Run 快照、执行证据、产物清单、证明状态与复跑结论。验收条件：解压审计包 → 五类文件齐全。
2. **导出留痕**：每次导出写审计事件（谁、何时、导出何 Run、格式）。验收条件：导出后审计查询可见。
3. **只读导出**：导出不得改变 Run 状态。验收条件：导出前后状态一致。

#### 5.4.2 交互流程

```plantuml
@startuml
actor 评委
participant "证据链" as EL
评委 -> EL : 请求审计包
EL -> EL : 权限校验 + 组装
EL --> 评委 : 压缩包(快照/证据/产物/证明/复跑)
EL -> EL : 写审计事件
@enduml
```

#### 5.4.3 异常场景

1. **产物缺失**
   a. 触发条件：部分产物被清理。
   b. 系统行为：审计包内附 `missing_artifacts.json` 并标注。
   c. 用户感知：明确「不完整」。
2. **导出超时**
   a. 触发条件：图表过多。
   b. 系统行为：转为异步任务并通知下载。
   c. 用户感知：任务 ID 与完成通知。

### 5.5 成果导出（GenUI / PDF / LaTeX）

#### 5.5.1 业务规则

1. **三形态同源**：三种导出必须来自同一份 Run 数据模型。验收条件：随机抽 3 个数值 → 三形态一致。
2. **降级标注**：降级 Run 的报告首页必须出现未验证声明。验收条件：构造降级 → 首页含声明。
3. **脱敏强制**：绝对路径替换为逻辑名；疑似密钥字符串打码。验收条件：扫描导出文本 → 无绝对路径。
4. **模板可配置**：报告章节顺序由模板数据决定。验收条件：切换模板 → 章节顺序变化且内容不乱。

#### 5.5.2 交互流程

```plantuml
@startuml
actor 科研人员
participant "证据链" as EL
participant "文档导出" as DOC
科研人员 -> EL : 导出(PDF/LaTeX/GenUI)
EL -> EL : 脱敏 + 降级检查
EL -> DOC : 渲染请求(数据模型)
DOC --> EL : 文件产物
EL --> 科研人员 : 下载链接 + 卡片
@enduml
```

#### 5.5.3 异常场景

1. **渲染失败**
   a. 触发条件：LaTeX 引擎缺失。
   b. 系统行为：回退为纯文本报告并说明。
   c. 用户感知：`render_fallback`。
2. **图表缺失**
   a. 触发条件：图表产物被清理。
   b. 系统行为：占位图 + 说明，不中断导出。
   c. 用户感知：报告中出现「图表缺失」占位。

### 5.6 权限与可见范围

#### 5.6.1 业务规则

1. **项目内可见**：Run 默认仅项目成员可见。验收条件：非成员查询 → 403。
2. **审计角色只读**：评委/审计角色只能读与导出，不能复跑。验收条件：审计角色点击复跑 → 403。
3. **越权必留痕**：越权访问写入审计。验收条件：审计查询可见失败记录。

#### 5.6.2 交互流程

```plantuml
@startuml
actor 用户
participant "证据链" as EL
participant "权限系统" as AUTH
用户 -> EL : 访问 Run
EL -> AUTH : 校验身份与项目范围
AUTH --> EL : 允许/拒绝
EL --> 用户 : 数据或 403
@enduml
```

#### 5.6.3 异常场景

1. **身份过期**
   a. 触发条件：令牌失效。
   b. 系统行为：返回 401 并提示重新登录。
   c. 用户感知：401。
2. **范围规则变更**
   a. 触发条件：管理员调整项目成员。
   b. 系统行为：立即生效，历史审计不变。
   c. 用户感知：下次访问即按新规则。

---

## 6. 数据约束

### 6.1 RunRecord（实验运行）

1. **runId**：必填，全局唯一，创建后不可变。
2. **runFingerprint**：必填，`sha256(canonical(params) + dataVersion + envFingerprint + codeCommit + seed)`；canonical 规则固定为“键升序、UTF-8、无多余空白”。用于判定两次执行是否同一实验，复跑必须保留 `originalRunId` 并生成新的 `replayRunId`。
2. **projectId**：必填，决定可见范围。
3. **goal**：必填，长度 1~2000 字符。
4. **params**：必填，键值对；值类型限字符串/数值/布尔/数组；序列化后参与哈希。
5. **envLockRef**：必填，指向 EnvLock 内容哈希。
6. **dataRefs**：必填，至少一项；元素含路径逻辑名、格式、内容哈希。
7. **codeCommit**：必填，可解析的提交标识。
8. **seeds**：必填，至少含一项 `name/value`。
9. **status**：必填，枚举 `draft`、`running`、`succeeded`、`failed`、`cancelled`。
10. **degraded**：必填布尔值；为真时必须提供 `degradedReason`。
11. **schemaVersion**：必填，语义化版本。

### 6.2 ReplayReport（复跑报告）

1. **sourceRunId / replayRunId**：必填且不同。
2. **verdict**：必填，取值 `consistent`、`inconsistent`、`partial`。
3. **items**：必填，每项含维度、字段路径、一致性判定、旧值、新值。
4. **envHashBefore / envHashAfter**：必填，用于环境一致性证明。

### 6.3 DiffReport（差异报告）

1. **runA / runB**：必填，必须同项目。
2. **dimensions**：必填，固定五维，每维至少一个条目。
3. **generatedAt**：必填，ISO-8601。

### 6.4 ExportArtifact（导出产物）

1. **runId / format**：必填，`format` 取值 `genui`、`pdf`、`latex`、`audit`。
2. **artifactRef**：必填，含内容哈希与大小。
3. **redacted**：必填布尔值；为假时必须给出未脱敏字段清单。
4. **degradedNotice**：当 Run 降级时必填，且必须出现在首页。
