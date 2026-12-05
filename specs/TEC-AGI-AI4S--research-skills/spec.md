# 需求规格：科研技能包与可信校验（research-skills）

> 阶段：spec
> 工程：`specs/TEC-AGI-AI4S--research-skills`
> 主工程：`specs/TEC-AGI-AI4S`（feature_name=`TEC-AGI-AI4S--research-skills`）
> 上游：`experiment-ledger v1`、`compute-bridge v1`（契约草案）；主工程 `research-skill-ecosystem.md`（已 confirm，2026-12-02）
> 模板：`skills/sdd/templates/spec_template.md`
> 日期：2026-12-02 · 版本 v1.1 · 状态：草稿（待闸口 confirm）
> 补充（2026-12-02）：技能来源策略见 `../TEC-AGI-AI4S/research-skill-ecosystem.md`——首批 ≤5 个外部科研技能复用适配，关键能力（引用核验/单位/评分卡）自研，高性能与强安全部分用仓颉加固；外部技能必须通过六步治理方可装载。

---

## 1. 组件定位

### 1.1 核心职责

本组件负责把科研工作拆成一组可安装、可评测的技能，并对「引用、单位、数值、结论」做可信校验，让智能体的科研输出从「读起来像论文」变成「可核对、可评分」。

### 1.2 核心输入

1. 用户的研究问题、领域约束与目标期刊/会议风格要求。
2. 检索来源：本地文献库、联网检索技能（`web-search-assistant`、`firecrawl-scraper`、`multi-search-engine`）返回的条目。
3. `experiment-ledger` 的 Run 证据：参数、数据画像、统计结果、图表、证明状态。
4. `compute-bridge` 的统计输出与方法声明。
5. 外部元数据服务：Crossref / DataCite 的 DOI 解析结果（离线时使用本地缓存）。

### 1.3 核心输出

1. 文献综述草稿：带 `[n]` 引用的结构化正文与参考文献表。
2. 假设与实验设计（DOE）卡片：变量、水平、样本量、检验方法、预期效应。
3. 统计结论：方法、假设、效应量、置信区间、p 值与解释。
4. 引用核验报告：逐条 `verified` / `unverified` / `mismatch`。
5. 单位与数值一致性报告：量纲、有效数字、单位换算问题清单。
6. 评分卡（ScoreCard）：六个维度的分数与依据。
7. 论文草稿与模拟评审意见。

### 1.4 职责边界

- **不负责**执行计算与生成图表：归 `compute-bridge`。
- **不负责**定理证明：归 `lean-verification`。
- **不负责**Run 快照与导出：归 `experiment-ledger`，本组件只消费。
- **不负责**替代同行评审：模拟评审是自检工具，不构成学术评价结论。
- **不负责**抓取绕过版权与访问控制的内容。

---

- **不把外部技能等同于自研能力**：平台内置应用（WorkBuddy Buddy 应用、BioNexus 等）不计入复用率；外部技能必须通过六步治理并保留来源档案，未治理不得装载。

## 2. 领域术语

**技能包（Skill Pack）**
: 一组以 `SKILL.md` 声明、可独立安装卸载的科研能力集合，每个技能对应一个可被模型调用的工具。

**引用核验（Citation Verification）**
: 通过 DOI 元数据比对，判断引用条目的标题、作者、年份、期刊是否与真实记录一致的过程。

**单位一致性（Unit Consistency）**
: 表达式中各量的量纲可约简为期望量纲，且数值换算系数正确的性质。

**假设卡（Hypothesis Card）**
: 把研究假设结构化为「自变量、因变量、控制变量、预期效应方向、检验方法、最小样本量」的记录。

**评分卡（ScoreCard）**
: 对一次 Run 的科研质量按固定 rubric 打分的结果，包含六维分数、总分、rubric 版本与逐项依据。

**模拟评审（Simulated Review）**
: 按给定评审 rubric 对草稿提出问题清单与修改建议的自检流程，明确标注「非正式评审」。

---

## 3. 角色与边界

### 3.1 核心角色

科研人员：使用技能完成综述、设计、写作与自检。
课题负责人：审阅评分卡与模拟评审意见，决定是否对外提交。
评委：现场查看引用核验与评分卡，核对可信度。
技能作者：新增或修订技能包，维护评测集。

### 3.2 外部系统

`experiment-ledger`：提供 Run 证据与导出能力。
`compute-bridge`：提供统计结果与方法。
检索类技能：提供文献条目。
Crossref / DataCite：DOI 元数据。
实验证据链：草稿导出为 PDF/LaTeX 由 `experiment-ledger` 的 ReportModel 渲染器承担；`doc-helper` 仅做摘要与文本预处理。

### 3.3 交互上下文

```plantuml
@startuml
left to right direction
actor 科研人员
actor 评委
rectangle "科研技能包与可信校验" as RS
rectangle "experiment-ledger" as EL
rectangle "compute-bridge" as CB
rectangle "检索技能" as SEARCH
rectangle "Crossref/DataCite" as DOI
rectangle "文档能力" as DOC

科研人员 --> RS : 综述/设计/写作/自检
评委 --> RS : 查看核验与评分卡
RS --> SEARCH : 文献检索
RS --> DOI : DOI 核验
RS --> CB : 统计结果
RS --> EL : Run 证据/报告导出
RS --> DOC : 草稿渲染
@enduml
```

---

## 4. DFX约束

### 4.1 性能

- 单次文献检索（10 条以内）≤ 60 秒。
- 单条引用核验 ≤ 5 秒，批量并发 4，20 条批量 ≤ 30 秒。
- 评分卡对单 Run 计算 ≤ 10 秒。
- 综述草稿生成（2000 字以内）≤ 120 秒。

### 4.2 可靠性

- 引用核验失败必须显式标注 `unverified`，禁止默认为通过。
- 外部元数据服务不可用时使用本地缓存，并在报告中标注「离线核验」。
- 评分卡同一 Run 重复计算结果一致（确定性评分规则）。

### 4.3 安全性

- 不抓取需登录或绕过付费墙的内容；遵守站点 robots 与许可。
- 上传的草稿与数据默认不出域；联网仅用于元数据查询。
- 技能权限逐项登记，默认全拒。

### 4.4 可维护性

- 每个技能独立目录、独立 `SKILL.md`、独立评测用例。
- 评分卡 rubric 版本化，规则变更必须升版本并保留旧版本结果可读。
- 日志字段：`skill`、`action`、`duration_ms`、`result`、`source`。

### 4.5 兼容性

- 技能以 AgentSkills 标准声明，可被其他兼容运行时装载。
- 新增技能不得修改既有技能契约；跨技能调用只走公开工具接口。

---

## 5. 核心能力

### 5.0 需求编号索引（EARS 摘要）

| 编号 | EARS 需求 | 归属小节 |
|---|---|---|
| REQ-RS-001 | When 提出研究问题，the system shall 返回带来源标注的文献综述草稿与参考文献表。 | 5.1 |
| REQ-RS-002 | The system shall 为每条引用标注来源类型（期刊/预印本/网页）与获取时间。 | 5.1 |
| REQ-RS-003 | When 生成假设，the system shall 输出自变量/因变量/控制变量/预期效应/检验方法/最小样本量六要素。 | 5.2 |
| REQ-RS-004 | If 样本量低于检验方法要求，then the system shall 拒绝给出显著性结论并提示补样。 | 5.2 |
| REQ-RS-005 | When 生成统计结论，the system shall 附方法、假设、效应量、置信区间与 p 值。 | 5.3 |
| REQ-RS-006 | When 核验引用，the system shall 逐条返回 `verified`/`unverified`/`mismatch` 并给出比对字段。 | 5.4 |
| REQ-RS-007 | If 元数据服务不可用，then the system shall 使用本地缓存并标注「离线核验」。 | 5.4 |
| REQ-RS-008 | When 校核表达式，the system shall 返回量纲是否一致、换算系数是否正确、有效数字是否合规。 | 5.5 |
| REQ-RS-009 | If 量纲不一致，then the system shall 指出不一致的项与期望量纲。 | 5.5 |
| REQ-RS-010 | When 生成论文草稿，the system shall 按选定模板组织章节并复用已核验引用。 | 5.6 |
| REQ-RS-011 | When 执行模拟评审，the system shall 输出问题清单与修改建议并标注「非正式评审」。 | 5.6 |
| REQ-RS-012 | When 对 Run 评分，the system shall 按六维 rubric 输出分数、总分与逐项依据。 | 5.7 |
| REQ-RS-013 | The system shall 保证同一 Run 的评分卡可重复且结果一致。 | 5.7 |
| REQ-RS-014 | When 运行演示沙盘，the system shall 在 3 分钟内完成「检索→设计→计算→证明→报告」主线。 | 5.8 |
| REQ-RS-015 | When 引入外部科研技能，the system shall 完成六步治理并留存来源、许可与安全扫描记录；未通过治理的技能不得装载。 | 5.9 |
| REQ-RS-016 | When 生成文献综述或核验引用，the system shall 优先使用已授权的国产权威数据连接器；不可用时回退公开源并标注来源与降级状态。 | 5.9 |
| REQ-RS-017 | The system shall 在技能清单中区分「开源可复用」「自研」「平台内置不可复用」三类，并禁止把平台内置能力计入复用率。 | 5.9 |

### 5.1 文献综述与检索

#### 5.1.1 业务规则

1. **来源必标**：每条引用必须有来源类型与获取时间。验收条件：缺来源 → 该条不得进入参考文献表。
2. **摘要不得伪造**：未获取到原文时只能引用题录信息，并标注「仅题录」。验收条件：抽查 3 条 → 摘要来源可追。
3. **去重**：按 DOI 优先、其次标题+年份去重。验收条件：重复条目只保留一条。
4. **禁止项**：禁止生成不存在的中文期刊名或虚构 DOI。

#### 5.1.2 交互流程

```plantuml
@startuml
actor 科研人员
participant "综述技能" as RS
participant "检索技能" as SEARCH
participant "DOI 服务" as DOI
科研人员 -> RS : 研究问题 + 范围
RS -> SEARCH : 检索关键词
SEARCH --> RS : 条目列表
RS -> DOI : 批量核验 DOI
DOI --> RS : 元数据
RS --> 科研人员 : 综述草稿 + 参考文献表 + 核验状态
@enduml
```

#### 5.1.3 异常场景

1. **检索为空**
   a. 触发条件：关键词过窄。
   b. 系统行为：返回同义词扩展建议，不编造条目。
   c. 用户感知：`no_results` + 建议关键词。
2. **条目信息不全**
   a. 触发条件：缺年份或作者。
   b. 系统行为：标注「信息不全」，不进入正文引用。
   c. 用户感知：清单中标黄。

### 5.2 假设生成与实验设计

#### 5.2.1 业务规则

1. **六要素齐全**：假设卡必须包含六要素。验收条件：缺一项 → 拒绝输出。
2. **可检验性**：假设必须给出可观测指标与判定阈值。验收条件：无阈值 → 视为不可检验并拒绝。
3. **样本量下限**：按检验方法给出最小样本量；低于下限时禁止给出显著性结论。验收条件：n=5 的 t 检验 → 提示补样。
4. **禁止项**：禁止把相关性表述为因果性。

#### 5.2.2 交互流程

```plantuml
@startuml
actor 科研人员
participant "假设/DOE 技能" as RS
participant "compute-bridge" as CB
科研人员 -> RS : 研究问题 + 变量候选
RS -> CB : 查询历史数据规模
CB --> RS : 样本量参考
RS --> 科研人员 : 假设卡 + 设计建议 + 最小样本量
@enduml
```

#### 5.2.3 异常场景

1. **变量不可观测**
   a. 触发条件：变量无法量化。
   b. 系统行为：要求替换为代理指标。
   c. 用户感知：`unmeasurable_variable`。
2. **设计冲突**
   a. 触发条件：因素间存在混杂。
   b. 系统行为：提示分层或随机化方案。
   c. 用户感知：冲突说明 + 建议。

### 5.3 统计检验与结论

#### 5.3.1 业务规则

1. **方法与假设必声明**：结论必须含方法名、前提假设、缺失值处理。验收条件：缺字段 → 拒绝输出。
2. **效应量优先于 p 值**：必须同时给出效应量与置信区间。验收条件：仅有 p 值 → 视为不完整。
3. **结论措辞受控**：不显著时禁止使用「证明无差异」。验收条件：p>0.05 → 措辞为「未发现显著差异」。
4. **禁止项**：禁止事后挑选指标（p-hacking）而不声明。

#### 5.3.2 交互流程

```plantuml
@startuml
participant "统计技能" as RS
participant "compute-bridge" as CB
participant "experiment-ledger" as EL
RS -> CB : 请求统计
CB --> RS : 统计量 + 方法
RS -> RS : 措辞与结论校验
RS -> EL : 写入结论与证据引用
@enduml
```

#### 5.3.3 异常场景

1. **方差齐性不满足**
   a. 触发条件：Levene 检验显著。
   b. 系统行为：改用 Welch 并声明。
   c. 用户感知：方法变更说明。
2. **多重比较**
   a. 触发条件：比较组数 >2。
   b. 系统行为：强制校正并报告校正方法。
   c. 用户感知：校正前后 p 值并列。

### 5.4 引用核验（DOI/Crossref）

#### 5.4.1 业务规则

1. **三态输出**：每条引用必须是 `verified`、`unverified`、`mismatch` 之一。验收条件：出现其他取值 → 缺陷。
2. **比对四字段**：标题、第一作者、年份、期刊/会议。验收条件：任一不一致即 `mismatch`。
3. **离线可降级**：无网络时用缓存，标注「离线核验」，缓存超过 90 天提示过期。
4. **禁止项**：禁止放宽标准把 `mismatch` 记为 `verified`。

#### 5.4.2 交互流程

```plantuml
@startuml
actor 评委
participant "引用核验技能" as RS
participant "Crossref" as DOI
评委 -> RS : 核验参考文献表
RS -> DOI : 逐条查询
DOI --> RS : 元数据
RS --> 评委 : 三态报告 + 比对字段
@enduml
```

#### 5.4.3 异常场景

1. **DOI 不存在**
   a. 触发条件：404。
   b. 系统行为：标 `unverified` 并保留原条目。
   c. 用户感知：标红 + 建议核对。
2. **限流**
   a. 触发条件：429。
   b. 系统行为：指数退避重试 3 次，仍失败转离线缓存。
   c. 用户感知：标注「限流降级」。

### 5.5 单位与数值一致性校核

#### 5.5.1 业务规则

1. **量纲必校验**：表达式两侧量纲必须一致。验收条件：`m/s + kg` → 不一致。
2. **换算系数校验**：单位换算必须给出系数与来源。验收条件：缺系数 → 拒绝。
3. **有效数字**：结果有效数字不得多于输入中最少者。验收条件：3 位输入不得输出 6 位。
4. **禁止项**：禁止静默丢弃单位。

#### 5.5.2 交互流程

```plantuml
@startuml
participant "实验记录" as EL
participant "单位校核技能" as RS
EL -> RS : 表达式 + 期望量纲
RS -> RS : 解析 + 约简 + 系数校验
RS --> EL : 一致性结论 + 问题项
@enduml
```

#### 5.5.3 异常场景

1. **无法解析**
   a. 触发条件：非法单位符号。
   b. 系统行为：返回解析错误位置。
   c. 用户感知：`parse_error` + 位置。
2. **混用单位制**
   a. 触发条件：英制与公制混用。
   b. 系统行为：提示统一并给出换算表。
   c. 用户感知：换算建议。

### 5.6 论文草稿与模拟评审

#### 5.6.1 业务规则

1. **模板驱动**：章节结构来自模板数据。验收条件：切换模板 → 章节变化。
2. **引用只可用已核验条目**：`unverified` 条目须显式标注。验收条件：正文出现未标注的未核验引用 → 缺陷。
3. **模拟评审标注**：输出首行必须写明「非正式评审，仅供自检」。验收条件：缺声明 → 拒绝输出。
4. **禁止项**：禁止伪造实验数据或图像。

#### 5.6.2 交互流程

```plantuml
@startuml
actor 课题负责人
participant "写作技能" as RS
participant "experiment-ledger" as EL
participant "评审技能" as PR
课题负责人 -> RS : 选择模板 + Run
RS -> EL : 取证据与图表
RS --> 课题负责人 : 草稿
课题负责人 -> PR : 请求模拟评审
PR --> 课题负责人 : 问题清单 + 建议
@enduml
```

#### 5.6.3 异常场景

1. **证据不足**
   a. 触发条件：Run 缺关键图表。
   b. 系统行为：草稿中留占位并标注。
   c. 用户感知：占位说明。
2. **模板冲突**
   a. 触发条件：用户要求章节与模板不符。
   b. 系统行为：以用户要求为准并记录偏离。
   c. 用户感知：偏离说明。

### 5.7 AI4S-Bench 评测与评分卡

#### 5.7.1 业务规则

1. **六维固定**：可复现性、证据完整性、统计严谨性、引用可信度、表达清晰度、结论克制度。验收条件：缺维度 → 拒绝出分。
2. **规则确定**：同一 Run 重复评分结果一致。验收条件：连续两次评分 → 分数相同。
3. **依据可追**：每维分数必须给出依据条目（Run 字段或证据引用）。验收条件：无依据 → 该维为 0 分并说明。
4. **禁止项**：禁止人工改分后不留痕。

#### 5.7.2 交互流程

```plantuml
@startuml
participant "评分技能" as RS
participant "experiment-ledger" as EL
RS -> EL : 读取 Run 证据
EL --> RS : Run + 产物 + 证明状态
RS -> RS : 六维规则计算
RS --> EL : ScoreCard(分数+依据+rubric版本)
@enduml
```

#### 5.7.3 异常场景

1. **证据缺失**
   a. 触发条件：证明状态缺失。
   b. 系统行为：可复现性维度记 0 并说明。
   c. 用户感知：低分原因明确。
2. **rubric 版本变更**
   a. 触发条件：规则升级。
   b. 系统行为：新旧版本结果并存，禁止混算。
   c. 用户感知：分数旁标注版本。

### 5.8 演示沙盘

#### 5.8.1 业务规则

1. **三分钟主线**：检索 → 假设 → 计算 → 证明 → 报告。验收条件：脚本端到端 ≤180 秒。
2. **失败可解释**：任一步失败必须输出可读原因与上一步产物。验收条件：构造失败 → 有原因与保留产物。
3. **禁止项**：禁止演示脚本使用网络非必需依赖（离线可跑）。

#### 5.8.2 交互流程

```plantuml
@startuml
actor 评委
participant "演示沙盘" as DEMO
participant "全部子系统" as ALL
评委 -> DEMO : 一键运行
DEMO -> ALL : 检索/设计/计算/证明/报告
ALL --> DEMO : 各阶段产物
DEMO --> 评委 : 三分钟结果 + 证据链接
@enduml
```

#### 5.8.3 异常场景

1. **工具链缺失**
   a. 触发条件：离线 Lean 未安装。
   b. 系统行为：跳过证明并标注降级，主线继续。
   c. 用户感知：明确「未验证」。
2. **数据路径不可用**
   a. 触发条件：示例数据未随包分发。
   b. 系统行为：提示安装示例数据包并中止。
   c. 用户感知：`sample_data_missing`。

### 5.9 外部技能引入与治理

本模块负责把 AgentSkills 生态与本地产研资源纳入技能库，但只复用「可治理、可评测、可离线」的部分。

#### 5.9.1 业务规则

1. **来源三分类**：每个技能必须标记为「开源可复用」「自研」「平台内置不可复用」。验收条件：技能清单中三类可统计，平台内置能力不计入复用率。
2. **六步治理**：引入外部技能必须依次完成来源与许可、安全扫描、依赖审计、适配、私有固化、自有评测。验收条件：六项记录缺一即拒绝装载。
3. **首批上限**：首批外部技能不超过 5 个，逐个评估。验收条件：超过上限需主工程闸口书面同意。
4. **国产权威数据优先**：文献综述与引用核验在已授权时优先使用万方/维普/知网连接器；不可用时回退 Crossref/公开源并标注。验收条件：报告中可见数据源与降级状态。
5. **禁止项**：禁止从未经核验的镜像仓直接装载；禁止把上游「无任务级评估」的宣传当作能力证明；禁止外部技能默认联网。验收条件：装载记录可追溯到上游原仓与 commit。

#### 5.9.2 交互流程

```plantuml
@startuml
actor 技能维护者
participant "research-skills" as RS
participant "外部技能仓库" as EXT
participant "安全与评测流水线" as SEC
participant "技能库" as LIB
技能维护者 -> EXT : 选定技能与 commit
EXT --> RS : 技能目录 + 许可 + 脚本
RS -> SEC : 六步治理（许可/扫描/依赖/适配/固化/评测）
SEC --> RS : 通过或拒绝 + 证据
alt 通过
  RS -> LIB : 私有固化并登记来源档案
  LIB --> 技能维护者 : 可装载
else 拒绝
  RS --> 技能维护者 : 原因与阻断项
end
@enduml
```

#### 5.9.3 异常场景

1. **许可不明**
   a. 触发条件：上游无 LICENSE 或禁止再分发。
   b. 系统行为：拒绝装载，记录 `license_unclear`。
   c. 用户感知：清单中标记不可用并给出来源。
2. **安全扫描高危**
   a. 触发条件：发现隐藏指令、混淆下载、外联未知域名。
   b. 系统行为：隔离样本，禁止进入技能库，输出扫描报告。
   c. 用户感知：`security_blocked`。
3. **依赖无法离线**
   a. 触发条件：脚本依赖需联网安装。
   b. 系统行为：拒绝或改为自研等价实现。
   c. 用户感知：`dependency_not_offline`。
4. **上游格式漂移**
   a. 触发条件：`SKILL.md` 结构或工具名变化导致适配失效。
   b. 系统行为：回滚到已固化版本，暂停升级。
   c. 用户感知：`upstream_incompatible`。

---

## 6. 数据约束

### 6.1 LiteratureItem（文献条目）

1. **doi**：可选，存在时格式必须为合法 DOI；缺失时必须有 `title + year`。
2. **title**：必填，长度 1~500 字符。
3. **authors**：必填，至少一位，元素为姓名字符串。
4. **year**：必填，取值 1900 至当前年份+1。
5. **venue**：可选，期刊/会议名。
6. **sourceType**：必填，取值 `journal`、`preprint`、`conference`、`web`。
7. **fetchedAt**：必填，ISO-8601。

### 6.2 CitationVerdict（引用核验结论）

1. **refId**：必填，指向被核验条目。
2. **status**：必填，取值 `verified`、`unverified`、`mismatch`。
3. **checkedFields**：必填，至少含 `title`、`firstAuthor`、`year`。
4. **mismatchDetail**：当 `status=mismatch` 时必填，逐字段给出现值与期望值。
5. **offline**：必填布尔值；为真时必须给出缓存时间。

### 6.3 HypothesisCard（假设卡）

1. **statement**：必填，一句可检验陈述。
2. **independent / dependent / controlled**：必填，各至少一项。
3. **expectedDirection**：必填，取值 `increase`、`decrease`、`no_direction`。
4. **testMethod**：必填，取值须在支持列表内。
5. **minSampleSize**：必填，正整数，且与方法匹配。
6. **decisionThreshold**：必填，给出判定阈值与依据。

### 6.4 UnitVerdict（单位校核结论）

1. **consistent**：必填布尔值。
2. **expectedDimension**：必填，量纲表达式。
3. **actualDimension**：必填，量纲表达式。
4. **conversionFactor**：需换算时必填，含数值与来源。
5. **significantDigits**：必填，整数，且不得超过输入最小值。

### 6.5 ScoreCard（评分卡）

1. **runId**：必填，指向存在的 Run。
2. **rubricVersion**：必填，语义化版本。
3. **dimensions**：必填，固定六维，每维含 `score`（0~100）与 `evidence`。
4. **total**：必填，按 rubric 权重计算，重复计算必须一致。
5. **degraded**：必填布尔值；Run 降级时总分不得高于 60。

### 6.6 SkillProvenance（技能来源档案）

1. **skillId**：必填，与技能目录名一致，全局唯一。
2. **reuseType**：必填，取值 `open_reuse`、`self_built`、`platform_builtin`；`platform_builtin` 不得计入复用率。
3. **sourceRepo / sourceCommit**：`open_reuse` 时必填，commit 必须为完整哈希。
4. **license**：必填，SPDX 标识或明确的许可名称。
5. **scanReport**：`open_reuse` 时必填，含扫描时间、工具与结论；存在高危项时不得为 `passed`。
6. **dependencyLock**：必填，列出运行依赖与版本，必须可离线安装。
7. **governanceStatus**：必填，取值 `pending`、`passed`、`rejected`；非 `passed` 不得装载。
8. **importedAt**：必填，ISO-8601。
