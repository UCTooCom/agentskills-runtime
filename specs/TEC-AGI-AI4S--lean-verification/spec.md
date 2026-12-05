# 需求规格：Lean 形式化验证插件（lean-verification）

> 阶段：spec
> 工程：`specs/TEC-AGI-AI4S--lean-verification`
> 主工程：`specs/TEC-AGI-AI4S`（feature_name=`TEC-AGI-AI4S--lean-verification`）
> 上游：`research.md`（主工程，已 confirm 2026-12-02）
> 模板：`skills/sdd/templates/spec_template.md`
> 日期：2026-12-01 · 版本 v1.0 · 状态：草稿（待闸口 confirm）

---

## 1. 组件定位

### 1.1 核心职责

本组件负责把科研结论与生成代码中的关键断言编译为 Lean 4 定理并执行机器证明，实现「AI 产出从看起来对升级为可机器验证」。它是 BP 中唯一的**承诺型缺口**，也是本工程一等奖叙事的承重墙。

### 1.2 核心输入

1. 来自 `experiment-ledger` 的验证请求：Run 标识、待验证断言、参数取值、数据集摘要。
2. 来自 `research-skills` 的模板查询请求：按领域（数值/单位/边界/守恒/单调/误差）取模板。
3. 来自技能调用方的定理源码：由模型按模板填参生成，或由用户手工提交。
4. 来自宿主的插件管理指令：安装、启停、卸载、健康检查。

### 1.3 核心输出

1. 返回给调用方的 `VerifyResult`：`proved` / `failed` / `timeout` / `toolchain_missing` / `invalid_input`，附耗时与诊断。
2. 落库的 `ProofArtifact`：定理源码、证明脚本、标准输出、工具链版本、内容哈希、执行时间。
3. 推送给 `experiment-ledger` 的证据事件：证明状态与产物引用。
4. 推送给宿主的健康与指标：就绪状态、并发占用、最近失败原因。

### 1.4 职责边界

- **不负责**数学命题的创造性提出：命题由科研技能与 SDD 文档给出，本组件只验证给出形式化的命题。
- **不负责**通用数学库建设：首版只覆盖 6 类定理模板，不承诺 Lean Mathlib 全量导入。
- **不负责**实验数据采集与统计：由 `compute-bridge` 完成，本组件只读取其产出的数据摘要。
- **不负责**报告排版：报告由 `experiment-ledger` 导出。
- **不做**在线定理搜索与云端证明服务：默认离线，禁止把源码外发。

---

## 2. 领域术语

**定理模板（Theorem Template）**
: 一类可参数化的 Lean 命题骨架，声明参数 schema、前置假设与结论形式，是本组件把「自然语言断言」转成「可编译定理」的唯一入口。

**断言（Claim）**
: 科研结论中可被形式化的最小命题单元，例如「拟合参数 a 的 95% 置信区间上界小于 0.3」。

**证明产物（ProofArtifact）**
: 一次验证产生的完整留痕，包含定理源码、证明脚本、Lean 版本、标准输出、内容哈希与耗时，用于第三方复核。

**证明状态（ProofStatus）**
: 验证结果的枚举值，取值 `proved`、`failed`、`timeout`、`toolchain_missing`、`invalid_input`，是证据链与报告的取值来源。

**工具链缺失（toolchain_missing）**
: 运行环境未安装或不可用 Lean 工具链时的显式状态；该状态禁止被任何下游改写为 `proved`。

**降级（Degraded）**
: 当证明不可执行时，Run 被标记为「未验证」而非「失败」；降级信息必须进入报告首页。

---

## 3. 角色与边界

### 3.1 核心角色

科研人员：提交断言、查看证明状态、下载证明产物。
决赛评委：现场触发一次证明，核对定理与数据的一致性。
平台管理员：安装/升级工具链、查看健康指标、执行卸载回滚。

### 3.2 外部系统

`experiment-ledger`：提供 Run 上下文，消费证明产物，负责写入证据链。
`research-skills`：提供模板查询与断言生成，消费模板描述。
宿主插件管理器：负责插件安装、启停、进程隔离与日志采集。
Lean 工具链：本组件拉起的本地进程，提供 `lean` 编译器能力。

### 3.3 交互上下文

```plantuml
@startuml
left to right direction
actor 科研人员
actor 评委
actor 平台管理员
rectangle "Lean 形式化验证插件" as LV
rectangle "experiment-ledger" as EL
rectangle "research-skills" as RS
rectangle "宿主插件管理器" as PM
rectangle "Lean 工具链" as LEAN

科研人员 --> LV : 提交断言/查看状态
评委 --> LV : 现场触发证明
平台管理员 --> LV : 安装/启停/卸载
LV --> EL : 证明产物与状态事件
RS --> LV : 模板查询/断言生成
LV --> RS : 模板描述
PM --> LV : 生命周期与隔离管理
LV --> LEAN : 本地进程调用(stdio)
@enduml
```

---

## 4. DFX约束

### 4.1 性能

- 模板类证明单次执行时间上限 120 秒（wall clock），超时即返回 `timeout` 并保留部分输出。
- 插件冷启动（含工具链探测）不超过 15 秒；就绪后模板查询响应不超过 300 毫秒。
- 单实例并发证明数上限 2，超限请求排队并返回排队位次，排队超 60 秒返回 `timeout`。
- 证明产物落库单条不超过 2 MB；超出时截断标准输出并保留哈希与首尾各 64 KB。

### 4.2 可靠性

- 单次证明失败不得导致插件进程崩溃；进程异常退出后 10 秒内由宿主拉起并恢复就绪状态。
- 证明结果幂等：同一 `theoremHash + toolchainVersion` 在 24 小时内复用缓存结果，缓存命中率与命中来源必须写入结果。
- 产物写入失败时，验证状态仍返回给调用方，同时在证据事件中标记 `artifact_persist_failed`。

### 4.3 安全性

- 插件默认全拒：未在 `permissions` 登记的能力不得调用。
- 证明在 L3 进程轨执行，禁止联网；工具链路径白名单化，禁止执行任意 shell。
- 定理源码落库前做长度与字符白名单校验，禁止 `import` 任意本地模块与文件系统读取指令。
- 所有验证调用写入审计日志：调用者、Run、定理哈希、状态、耗时。

### 4.4 可维护性

- 必须输出结构化日志字段：`plugin`、`run_id`、`theorem_id`、`status`、`duration_ms`、`toolchain_version`。
- 暴露健康指标：`ready`、`queue_depth`、`inflight`、`fail_count_1h`、`cache_hit_rate`。
- 模板库以数据文件交付，新增模板不改代码、不重编插件。

### 4.5 兼容性

- 插件接口版本 `v1`；`VerifyResult` 新增字段按 minor 演进，禁止删除既有字段。
- 工具链版本变化必须写入产物；跨版本复跑不一致时返回 `toolchain_mismatch` 而不是静默通过。
- 未安装工具链时插件仍可安装与查询模板，仅证明能力不可用。

---

## 5. 核心能力

### 5.0 需求编号索引（EARS 摘要）

| 编号 | EARS 需求 | 归属小节 |
|---|---|---|
| REQ-LV-001 | When 插件安装完成，the system shall 执行一次工具链探测并返回 `toolchain_ready` 或 `toolchain_missing`。 | 5.1 |
| REQ-LV-002 | While 插件处于未就绪状态，the system shall 拒绝证明请求且不进入排队。 | 5.1 |
| REQ-LV-003 | When 管理员卸载或停用插件，the system shall 等待在途证明返回终态后再释放进程。 | 5.1 |
| REQ-LV-004 | When 调用方查询模板，the system shall 返回六类模板且每个模板的 paramsSchema 完整。 | 5.2 |
| REQ-LV-005 | Where 请求未指定模板版本，the system shall 使用最新稳定版并在结果中回显版本号。 | 5.2 |
| REQ-LV-006 | If 模板参数越界或 schema 不匹配，then the system shall 在编译前返回 `invalid_input` 并定位字段。 | 5.2 |
| REQ-LV-007 | When 收到证明请求，the system shall 先编译后证明，且状态只能按 `pending→running→终态` 流转。 | 5.3 |
| REQ-LV-008 | If 证明执行超过 120 秒，then the system shall 强杀进程并返回 `timeout`，保留部分输出。 | 5.3 |
| REQ-LV-009 | When 并发证明数超过 2，the system shall 排队并返回位次，排队超 60 秒转 `timeout`。 | 5.3 |
| REQ-LV-010 | The system shall 为每次验证落库 ProofArtifact，并保证同版本可复算一致。 | 5.4 |
| REQ-LV-011 | If 工具链缺失或产物落库失败，then the system shall 将 Run 标记 `degraded` 且禁止展示证明徽标。 | 5.4 |
| REQ-LV-012 | The system shall 禁止插件联网与读取白名单外路径，并记录全部验证调用的审计日志。 | 4.3 |

### 5.1 插件生命周期与健康检查

#### 5.1.1 业务规则

1. **安装即探测**：安装完成后必须执行一次工具链探测，探测结果写入插件状态。验收条件：安装后查询状态 → 返回 `toolchain_ready` 或 `toolchain_missing`，二者必居其一。
2. **就绪门禁**：仅当状态为 `toolchain_ready` 时接受证明请求。验收条件：未就绪时提交证明 → 返回 `toolchain_missing`，不进入排队。
3. **优雅卸载**：卸载时必须等待在途证明结束或超时终止。验收条件：卸载时存在在途请求 → 先返回其终态，再释放进程。
4. **禁止项**：禁止在插件内启动常驻网络监听。验收条件：端口扫描插件进程 → 无监听端口。

#### 5.1.2 交互流程

```plantuml
@startuml
actor 平台管理员
participant "宿主插件管理器" as PM
participant "Lean 验证插件" as LV
participant "Lean 工具链" as LEAN
平台管理员 -> PM : 安装/启用
PM -> LV : 启动进程(隔离轨)
LV -> LEAN : 探测版本
LEAN --> LV : 版本号或失败
LV --> PM : 就绪/缺失状态
平台管理员 -> LV : 查询健康
LV --> 平台管理员 : ready/queue/inflight
@enduml
```

#### 5.1.3 异常场景

1. **工具链缺失**
   a. 触发条件：探测时找不到 `lean` 可执行文件或版本低于要求。
   b. 系统行为：插件保持可安装、可查询模板，证明入口直接拒绝。
   c. 用户感知：返回 `toolchain_missing`，附安装指引链接与期望版本。
2. **进程被宿主终止**
   a. 触发条件：宿主因资源超限杀掉插件进程。
   b. 系统行为：宿主按退避策略重启，最多 3 次；期间请求失败。
   c. 用户感知：返回 `plugin_unavailable`，提示重试。
3. **版本不匹配**
   a. 触发条件：产物记录的版本与当前工具链版本不一致。
   b. 系统行为：拒绝复用缓存，重新证明并标记版本差异。
   c. 用户感知：返回结果中 `toolchain_mismatch=true`。

### 5.2 定理模板库

#### 5.2.1 业务规则

1. **模板必声明参数 schema**：每个模板必须给出参数名、类型、取值范围与单位。验收条件：查询模板 → 返回完整 schema，缺字段即视为模板非法并拒绝加载。
2. **模板分类固定为六类**：数值等价、单位一致、边界约束、守恒关系、单调性、误差上界。验收条件：加载模板 → 六类之外的类型被拒绝并记录原因。
3. **模板可版本化**：同一模板允许多版本并存，请求必须显式指定版本或取最新稳定版。验收条件：未指定版本 → 使用最新稳定版并在结果中回显版本号。
4. **禁止项**：禁止模板内包含未经白名单校验的文件读取或网络访问。

#### 5.2.2 交互流程

```plantuml
@startuml
participant "research-skills" as RS
participant "Lean 验证插件" as LV
RS -> LV : 查询模板列表
LV --> RS : 模板描述(六类/schema/版本)
RS -> LV : 按模板生成定理并提交
LV --> RS : 编译结果与诊断
@enduml
```

#### 5.2.3 异常场景

1. **模板参数越界**
   a. 触发条件：提交参数超出 schema 声明范围。
   b. 系统行为：不进入 Lean 编译，直接返回参数错误定位。
   c. 用户感知：`invalid_input` + 字段名 + 期望范围。
2. **模板文件损坏**
   a. 触发条件：模板 JSON 解析失败。
   b. 系统行为：跳过该模板并告警，其余模板正常加载。
   c. 用户感知：模板列表中不含该模板，健康指标 `template_load_errors` 加一。

### 5.3 断言编译与机器证明

#### 5.3.1 业务规则

1. **先编译后证明**：必须先做语法与类型检查，通过后才执行证明。验收条件：语法错误 → 返回 `invalid_input`，不产生证明耗时。
2. **状态机封闭**：`pending → running → proved|failed|timeout`，禁止跳过 `running` 直接成功。验收条件：任意结果查询 → 状态值属于枚举集合。
3. **超时硬约束**：执行超过 120 秒必须终止进程并返回 `timeout`。验收条件：构造耗时证明 → 121 秒内返回 `timeout`。
4. **证明必须可复算**：结果必须记录定理哈希与工具链版本，供第三方复算。验收条件：用同一产物复算 → 哈希一致。
5. **禁止项**：禁止把 `failed` 或 `timeout` 记为通过；禁止在未执行时返回 `proved`。

#### 5.3.2 交互流程

```plantuml
@startuml
participant "experiment-ledger" as EL
participant "Lean 验证插件" as LV
participant "Lean 工具链" as LEAN
EL -> LV : 提交 VerifyRequest
LV -> LV : 参数校验 + 模板渲染
LV -> LEAN : 编译定理
LEAN --> LV : 编译诊断
LV -> LEAN : 执行证明
LEAN --> LV : proved/failed + 输出
LV -> EL : 状态 + 产物引用
@enduml
```

#### 5.3.3 异常场景

1. **证明不成立**
   a. 触发条件：Lean 返回目标未闭合。
   b. 系统行为：保留失败位置与错误信息，状态置 `failed`。
   c. 用户感知：可读的错误摘要 + 完整日志下载链接。
2. **资源超限**
   a. 触发条件：内存超过 2 GB 或进程被 OOM。
   b. 系统行为：终止并回收，状态置 `failed` 且标记 `oom=true`。
   c. 用户感知：提示缩小定理规模或分段证明。
3. **并发抢占**
   a. 触发条件：并发请求超过 2。
   b. 系统行为：排队并回传位次；超过 60 秒转 `timeout`。
   c. 用户感知：显示排队位次与预计等待。

### 5.4 证明产物、回放与降级

#### 5.4.1 业务规则

1. **产物必落库**：每次验证无论成败都必须产生产物记录。验收条件：查询 Run 证明历史 → 至少一条记录，含状态与哈希。
2. **产物可回放**：给定产物可在同版本工具链下重放。验收条件：回放结果与原始状态一致率 100%。
3. **降级显式化**：工具链缺失或产物落库失败时，Run 标记 `degraded` 并在报告首页提示「未验证」。验收条件：构造缺失场景 → 报告首页出现未验证声明。
4. **禁止项**：禁止降级后仍展示「已证明」徽标。

#### 5.4.2 交互流程

```plantuml
@startuml
actor 评委
participant "experiment-ledger" as EL
participant "Lean 验证插件" as LV
评委 -> EL : 打开 Run 证据页
EL -> LV : 索取 ProofArtifact
LV --> EL : 定理/证明/版本/哈希
EL --> 评委 : 证据页 + 未验证声明(如降级)
评委 -> EL : 点击复算
EL -> LV : 重放请求
LV --> EL : 状态一致/不一致
@enduml
```

#### 5.4.3 异常场景

1. **产物丢失**
   a. 触发条件：产物记录被清理。
   b. 系统行为：证据页显示 `artifact_missing`，禁止展示证明徽标。
   c. 用户感知：提示重新验证。
2. **回放不一致**
   a. 触发条件：版本或环境变化导致状态不同。
   b. 系统行为：标记 `replay_mismatch`，保留两次输出。
   c. 用户感知：并列展示差异，提示锁定环境。

---

## 6. 数据约束

### 6.1 VerifyRequest（验证请求）

1. **runId**：必填，非空字符串；仅做 UUID 格式校验并随产物落库关联，**不得反向调用 experiment-ledger 查询存在性**（保持 IF 单向）。
2. **theoremId**：必填，全局唯一，格式 `lv-<模板ID>-<8位哈希>`。
3. **templateId / templateVersion**：必填；版本缺省取最新稳定版。
4. **params**：必填，键集合必须与模板 schema 完全一致，不得多余字段。
5. **theoremSource**：必填，长度 1~20000 字符，仅允许白名单字符集。
6. **timeoutMs**：可选，缺省 120000，取值范围 1000~120000。

### 6.2 VerifyResult（验证结果）

1. **status**：必填，枚举 `proved` / `failed` / `timeout` / `toolchain_missing` / `invalid_input` / `plugin_unavailable`。
2. **durationMs**：必填，非负整数。
3. **theoremHash**：必填，SHA-256 十六进制字符串。
4. **toolchainVersion**：必填，格式 `lean-<主>.<次>.<修订>`。
5. **cacheHit**：必填布尔值；为真时必须回显原始产物引用。
6. **diagnostics**：失败必填，含错误码、位置（行号可空）、摘要（≤2000 字符）。

### 6.3 ProofArtifact（证明产物）

1. **runId / theoremId**：必填且相互关联。
2. **theoremSource / proofScript**：必填，落库前做字符白名单校验。
3. **stdoutTail**：可选，最多保留首尾各 64 KB。
4. **contentHash**：必填，覆盖定理源码与证明脚本。
5. **createdAt**：必填，ISO-8601 时间。
6. **degradedReason**：当状态非 `proved` 且非 `failed` 时必填。

### 6.4 TemplateDescriptor（模板描述）

1. **id**：必填，六类前缀之一（`num`/`unit`/`bound`/`conserv`/`mono`/`error`）。
2. **version**：必填，语义化版本。
3. **paramsSchema**：必填，每个参数含名称、类型、范围、单位、是否必填。
4. **claimPattern**：必填，描述该模板可形式化的断言句式。
5. **exampleSource**：必填，提供一个可编译通过的示例定理源码。
