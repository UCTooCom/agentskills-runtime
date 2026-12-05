# 需求规格：科学计算与数据互操作桥（compute-bridge）

> 阶段：spec
> 工程：`specs/TEC-AGI-AI4S--compute-bridge`
> 主工程：`specs/TEC-AGI-AI4S`（feature_name=`TEC-AGI-AI4S--compute-bridge`）
> 上游：主工程 `research.md`、`research-scientific-lib.md`、`research-skill-ecosystem.md`（已 confirm，2026-12-02）
> 模板：`skills/sdd/templates/spec_template.md`
> 日期：2026-12-02 · 版本 v1.1 · 状态：草稿（待闸口 confirm）

---

## 1. 组件定位

### 1.1 核心职责

本组件负责为科研智能体提供可保持状态的科学计算会话、可复现的依赖环境、结构化数据读取与统计分析能力，使「自动化研发平台」不只停留在代码生成，而能真正跑数据、出图表、得出结论。

### 1.2 核心输入

1. 技能或 `experiment-ledger` 发起的内核操作请求：创建会话、执行代码、重置、关闭。
2. 数据文件路径与格式提示：CSV、Parquet、HDF5、NetCDF（本地路径，禁止 URL 直取）。
3. 依赖声明：`requirements.txt`、`pyproject.toml` 或 `renv.lock` 的引用路径。
4. 调度请求：本地进程或 SLURM 集群作业描述。
5. 绘图请求：图表类型、变量映射、样式与输出格式。

### 1.3 核心输出

1. 执行结果：标准输出、标准错误、退出码、耗时、产物引用。
2. `EnvLock`：语言、解释器版本、依赖包及版本、操作系统、平台标识、内容哈希。
3. `DataProfile`：行数、列名与类型、缺失率、分位摘要、样例行。
4. 图表产物：PNG/SVG 文件与结构化描述（供 GenUI 卡片复用）。
5. 作业句柄与状态：作业 ID、队列状态、资源使用、结束码。

### 1.4 职责边界

- **不负责**运行编排与证据固化：Run 的创建、复跑、导出归 `experiment-ledger`。
- **不负责**定理证明：归 `lean-verification`。
- **不负责**文献检索与写作：归 `research-skills`。
- **不负责**集群运维：SLURM 仅作为可选后端，不管理节点与队列本身。
- **不提供**任意网络抓取：数据必须已在本地或已挂载存储中；联网抓取由既有 `web-search-assistant`、`firecrawl-scraper` 负责。

---

- **不打包原生内核进 `libs/`**：仓颉 scientific 库以独立 CLI（`science_native`）调用，禁止把其 `.dll/.so` 链接进宿主或注入宿主 PATH；宿主代码与构建参数保持零改动。

## 2. 领域术语

**内核会话（Kernel Session）**
: 一个可保持内存状态的解释器进程，支持多次执行且变量在同一会话内可见；会话有唯一标识与生命周期。

**依赖锁（EnvLock）**
: 对一次计算所依赖的解释器版本、包名与版本、平台信息做快照并计算哈希的不可变记录，用于复跑校验。

**数据画像（DataProfile）**
: 对数据文件的结构化描述，包含行数、列类型、缺失率、数值分位与样例，不包含全量数据。

**产物引用（ArtifactRef）**
: 指向落库产物的稳定引用，包含类型、路径或存储键、内容哈希、大小。

**调度后端（Scheduler Backend）**
: 计算任务的执行位置，取值 `local` 或 `slurm`；同一请求只能指定一种。

**数据不出域**
: 计算与数据读取默认在宿主本机或用户指定挂载目录内完成，默认禁止把原始数据上传外部服务。

---

## 3. 角色与边界

### 3.1 核心角色

科研人员：创建会话、提交代码、查看画像与图表。
科研技能作者：以工具方式调用数据读取与统计能力。
平台管理员：配置解释器路径、依赖镜像源、调度后端与资源上限。

### 3.2 外部系统

`experiment-ledger`：消费 EnvLock、DataProfile、图表产物，写入 Run 快照。
`lean-verification`：消费数值结果作为定理参数（单向）。
本地操作系统进程：内核与作业的实际执行载体。
SLURM 集群（可选）：`sbatch`/`squeue` 命令对接。
宿主工具层（既有，不新增代码）：把本组件能力暴露为 LLM 可见工具。

### 3.3 交互上下文

```plantuml
@startuml
left to right direction
actor 科研人员
actor 平台管理员
rectangle "科学计算与数据互操作桥" as CB
rectangle "experiment-ledger" as EL
rectangle "lean-verification" as LV
rectangle "宿主工具层" as TOOL
rectangle "本地/ SLURM 调度" as SCH

科研人员 --> CB : 会话/执行/绘图
平台管理员 --> CB : 解释器/资源/后端配置
TOOL --> CB : 工具调用
CB --> EL : EnvLock/DataProfile/产物
CB --> LV : 数值结果(只读)
CB --> SCH : 作业提交/状态查询
@enduml
```

---

## 4. DFX约束

### 4.1 性能

- 内核冷启动 ≤ 10 秒；就绪后单次执行排队等待 ≤ 1 秒（无并发冲突时）。
- 单次执行默认超时 600 秒，可按请求下调，上限不超过 3600 秒。
- 数据画像对 1 GB CSV 的完成时间 ≤ 60 秒，且内存占用不超过文件大小的 1.5 倍（流式分块）。
- 单机并发会话上限 4，超限请求返回排队位次。

### 4.2 可靠性

- 会话崩溃后状态置 `crashed`，下一次执行自动重建会话并明确告知调用方「变量已丢失」。
- 依赖锁计算失败时禁止执行，返回 `env_lock_failed`，不得以「无锁」方式继续。
- 作业提交失败可重试 3 次（指数退避），仍失败则返回可读原因。

### 4.3 安全性

- 默认禁止联网；执行代码中的网络访问由运行环境网络策略阻断，并在结果中标记 `network_blocked` 事件。
- 数据路径必须位于配置的允许根目录内，越界返回 `path_not_allowed`。
- 所有执行调用记录审计：会话、代码哈希、耗时、退出码、调用者。
- 依赖安装仅允许来自配置的离线包目录或内网镜像，禁止任意公网源。

### 4.4 可维护性

- 结构化日志字段：`session_id`、`kind`、`duration_ms`、`exit_code`、`memory_mb`、`backend`。
- 指标：`sessions_active`、`exec_total`、`exec_fail_total`、`queue_depth`、`memory_peak_mb`。
- 能力以技能目录交付，新增数据格式通过新增适配器实现，不改宿主代码。

### 4.5 兼容性

- 支持 Python 3.11 及以上；R 支持为可选能力，未安装时明确返回 `runtime_missing`。
- 数据格式适配器按 `format` 字段路由；未知格式返回 `unsupported_format` 并给出已支持列表。
- 调度后端可缺省为 `local`；SLURM 不可用时不得阻断本地能力。

---

## 5. 核心能力

### 5.0 需求编号索引（EARS 摘要）

| 编号 | EARS 需求 | 归属小节 |
|---|---|---|
| REQ-CB-001 | When 收到创建会话请求，the system shall 在 10 秒内返回带 `session_id` 的就绪会话或可读失败原因。 | 5.1 |
| REQ-CB-002 | When 在同一会话内连续执行代码，the system shall 保持变量状态直至会话关闭或崩溃。 | 5.1 |
| REQ-CB-003 | If 单次执行超过请求超时，then the system shall 终止该次执行并保留会话可用（除非会话崩溃）。 | 5.1 |
| REQ-CB-004 | When 执行前，the system shall 计算并返回 EnvLock，且锁内容哈希随依赖变化而变化。 | 5.2 |
| REQ-CB-005 | If EnvLock 计算失败，then the system shall 拒绝执行并返回 `env_lock_failed`。 | 5.2 |
| REQ-CB-006 | When 读取 CSV/Parquet/HDF5/NetCDF，the system shall 返回 DataProfile 且不加载全量数据到内存。 | 5.3 |
| REQ-CB-007 | If 数据路径越出允许根目录，then the system shall 返回 `path_not_allowed` 且不读取文件。 | 5.3 |
| REQ-CB-008 | When 收到绘图请求，the system shall 产出图像产物与结构化图表描述，二者内容一致。 | 5.4 |
| REQ-CB-009 | When 收到统计请求，the system shall 返回可复算的统计量并标注所用方法与缺失值处理方式。 | 5.4 |
| REQ-CB-010 | Where 调度后端为 `slurm`，the system shall 通过 `sbatch` 提交并可按作业 ID 查询状态。 | 5.5 |
| REQ-CB-011 | If 指定后端不可用，then the system shall 明确报错且不得静默降级为其他后端。 | 5.5 |
| REQ-CB-012 | The system shall 默认阻断执行代码的网络访问，并记录 `network_blocked` 审计事件。 | 4.3 |
| REQ-CB-013（P2 可选） | Where 原生数值内核可用，the system shall 以独立进程调用并保持宿主零链接改动。 | 5.6 |
| REQ-CB-014（P2 可选） | When 原生与 Python 后端同时可用，the system shall 按权威分工执行，并以 ≥10 组基准做交叉校验，相对误差 >1e-9 时拒绝标记通过。 | 5.6 |

### 5.1 内核会话管理

#### 5.1.1 业务规则

1. **会话必须可标识**：创建成功后返回 `session_id`，后续执行必须携带该标识。验收条件：缺少 `session_id` 的执行 → 返回 `invalid_input`。
2. **状态隔离**：不同会话的变量互不可见。验收条件：在会话 A 定义变量，会话 B 读取 → 报未定义。
3. **显式关闭**：会话关闭后再次执行返回 `session_closed`。验收条件：关闭后执行 → 该错误码。
4. **禁止项**：禁止跨用户复用会话（会话与调用者身份绑定）。

#### 5.1.2 交互流程

```plantuml
@startuml
actor 科研人员
participant "宿主工具层" as TOOL
participant "计算桥" as CB
participant "解释器进程" as PY
科研人员 -> TOOL : 创建会话
TOOL -> CB : kernel.create
CB -> PY : 启动解释器
CB --> TOOL : session_id + 状态
科研人员 -> TOOL : 执行代码
TOOL -> CB : kernel.exec(session_id, code)
CB -> PY : 执行
PY --> CB : stdout/stderr/exit
CB --> TOOL : 结果 + 产物引用
@enduml
```

#### 5.1.3 异常场景

1. **会话崩溃**
   a. 触发条件：解释器进程异常退出。
   b. 系统行为：状态置 `crashed`；下次执行前重建并提示变量丢失。
   c. 用户感知：`session_crashed_restarted` 警告 + 新会话标识。
2. **并发冲突**
   a. 触发条件：同一会话同时收到两次执行。
   b. 系统行为：串行化，后到者排队。
   c. 用户感知：排队位次与等待时间。
3. **超时**
   a. 触发条件：执行超过请求超时。
   b. 系统行为：终止本次执行，会话保留（若进程健康）。
   c. 用户感知：`timeout` + 已产生的部分输出。

### 5.2 依赖锁定与环境快照

#### 5.2.1 业务规则

1. **执行前必锁**：任何执行都必须先产出 EnvLock 并随结果返回。验收条件：结果中 `env_lock` 缺失 → 视为实现缺陷，P0。
2. **锁不可变**：同一 Run 的 EnvLock 生成后不可修改；依赖变更只能新建会话。验收条件：尝试修改 → 被拒绝。
3. **哈希可复算**：锁哈希由「语言+解释器版本+包名版本排序+平台」计算，重算一致。验收条件：同环境两次计算 → 哈希相同。
4. **禁止项**：禁止在未锁定的环境中执行并向调用方返回「成功」。

#### 5.2.2 交互流程

```plantuml
@startuml
participant "experiment-ledger" as EL
participant "计算桥" as CB
EL -> CB : 请求执行(含依赖声明)
CB -> CB : 解析依赖 + 计算哈希
CB --> EL : EnvLock
EL -> CB : 确认(或直接执行)
CB --> EL : 执行结果(再次回显 EnvLock)
@enduml
```

#### 5.2.3 异常场景

1. **依赖缺失**
   a. 触发条件：声明的包在离线目录/内网镜像中不存在。
   b. 系统行为：不执行，返回缺失清单。
   c. 用户感知：`dependency_missing` + 包名列表。
2. **版本冲突**
   a. 触发条件：依赖求解无解。
   b. 系统行为：返回求解器摘要，不安装任何包。
   c. 用户感知：`dependency_conflict` + 冲突对。

### 5.3 数据资产读取与画像

#### 5.3.1 业务规则

1. **格式白名单**：仅支持 CSV、Parquet、HDF5、NetCDF。验收条件：传入 `.xlsx` → `unsupported_format`。
2. **流式画像**：画像过程不得把全量数据读入内存。验收条件：1 GB CSV 画像内存峰值 ≤1.5 倍文件大小。
3. **画像必含缺失率与类型**：每列须给出类型与缺失率。验收条件：缺字段 → `invalid_input`。
4. **禁止项**：禁止通过 URL 直接读取远程数据；禁止读取允许根目录外路径。

#### 5.3.2 交互流程

```plantuml
@startuml
participant "research-skills" as RS
participant "计算桥" as CB
participant "本地文件系统" as FS
RS -> CB : data.inspect(path, format)
CB -> CB : 路径白名单校验
CB -> FS : 分块读取
FS --> CB : 块数据
CB --> RS : DataProfile(列/类型/缺失率/分位)
@enduml
```

#### 5.3.3 异常场景

1. **编码错误**
   a. 触发条件：CSV 非 UTF-8 且未声明编码。
   b. 系统行为：尝试常见编码探测，失败则返回错误。
   c. 用户感知：`encoding_error` + 建议编码。
2. **损坏文件**
   a. 触发条件：Parquet/HDF5 截断。
   b. 系统行为：返回可读错误与已解析行数。
   c. 用户感知：`corrupt_file` + 部分画像。

### 5.4 统计分析与绘图

#### 5.4.1 业务规则

1. **方法必声明**：统计结果必须附方法名、假设与缺失值处理策略。验收条件：结果缺方法字段 → 拒绝返回。
2. **图数一致**：图表描述中的系列数据必须与图像内容同源。验收条件：抽样核对 3 个数据点 → 一致。
3. **产物必登记**：图表必须产出 ArtifactRef 并带内容哈希。验收条件：无哈希 → 拒绝落库。
4. **禁止项**：禁止在统计中静默丢弃缺失值而不声明。

#### 5.4.2 交互流程

```plantuml
@startuml
actor 科研人员
participant "计算桥" as CB
participant "experiment-ledger" as EL
科研人员 -> CB : 绘图/统计请求
CB -> CB : 计算 + 生成图像
CB --> 科研人员 : 图像 + 结构化描述
CB -> EL : ArtifactRef(哈希/大小/类型)
EL --> 科研人员 : 卡片展示
@enduml
```

#### 5.4.3 异常场景

1. **样本量不足**
   a. 触发条件：统计检验样本低于方法要求。
   b. 系统行为：返回提示而非强行计算。
   c. 用户感知：`insufficient_sample` + 最小样本量。
2. **绘图数据为空**
   a. 触发条件：筛选后无数据。
   b. 系统行为：生成空图并标注原因。
   c. 用户感知：`empty_dataset` 说明。

### 5.5 计算任务调度

#### 5.5.1 业务规则

1. **后端显式**：请求必须指定 `backend`，缺省为 `local`。验收条件：请求未指定 → 使用 local 并回显。
2. **资源上限**：CPU 与内存不得超过配置上限。验收条件：超限请求 → `resource_exceeded`。
3. **作业可查询**：提交后返回 `job_id`，可按 ID 查询状态。验收条件：查询未知 ID → `job_not_found`。
4. **禁止项**：禁止在后端不可用时静默改用其他后端。

#### 5.5.2 交互流程

```plantuml
@startuml
participant "实验编排" as EL
participant "计算桥" as CB
participant "SLURM" as SL
EL -> CB : job.submit(JobSpec)
CB -> SL : sbatch
SL --> CB : job_id
CB --> EL : JobHandle
EL -> CB : job.status(job_id)
CB -> SL : squeue/sacct
SL --> CB : 状态
CB --> EL : 状态 + 资源使用
@enduml
```

#### 5.5.3 异常场景

1. **集群不可达**
   a. 触发条件：`sbatch` 超时或认证失败。
   b. 系统行为：重试 3 次后返回失败，不降级。
   c. 用户感知：`backend_unavailable` + 建议改用 local。
2. **作业被抢占**
   a. 触发条件：集群策略取消作业。
   b. 系统行为：状态置 `cancelled` 并保留日志。
   c. 用户感知：可查看取消原因。

### 5.6 原生数值内核（P2 可选后端，暂缓）

> 优先级 P2：2026-12-02 决定暂缓，当前不实现、不启动 POC；以下规则作为未来启动时的验收基线，**不计入本次一等奖 MVP**。

本模块把仓颉科学计算库作为「可选数值后端」，以独立 CLI 进程接入，用于线性代数、统计检验、FFT、ODE 与无头绘图；不替代 Python 的数据 IO、会话与调度职责。

#### 5.6.1 业务规则

1. **独立进程**：当请求指定 `backend=science_native` 时，系统必须通过独立进程调用 CLI，禁止把原生库链接进宿主或注入宿主 PATH。验收条件：宿主构建参数与依赖清单无新增原生库。
2. **权威分工**：线性代数、统计检验、FFT、ODE、PNG/SVG 绘图的权威实现为原生内核；CSV/Parquet/HDF5/NetCDF 读取、会话状态、调度与产物登记仍以 Python 侧为权威。验收条件：同一运算只有一条权威路径，报告中标注后端。
3. **交叉校验**：首次启用或版本升级时，必须用 ≥10 组基准与 numpy/scipy 比对，相对误差 ≤1e-9。验收条件：超差即阻断发布并输出差异明细。
4. **显式降级**：若原生内核不可用，系统必须回退 Python 后端并在结果中标注 `backend=python`，禁止静默降级。验收条件：返回体与 Run 快照均可看到实际后端。
5. **禁止项**：禁止原生内核进程联网；禁止在未通过六道门槛（cjc 1.1.3 重编译、离线 DLL、无头出图、ARM 验证、NOTICE、交叉校验）前将其设为默认后端。验收条件：断网可运行；未过门槛时 `backend` 强制为 Python。

#### 5.6.2 交互流程

```plantuml
@startuml
actor 科研人员
participant "compute-bridge 插件" as CB
participant "science_native CLI" as NAT
participant "Python 内核" as PY
科研人员 -> CB : 统计/线代/FFT/ODE/绘图请求
CB -> CB : 校验后端与权限
alt backend = science_native 且可用
  CB -> NAT : JSON 请求（stdin）
  NAT --> CB : JSON 结果 + 产物路径
  CB -> CB : 交叉校验/登记产物
else 原生不可用
  CB -> PY : 等价调用
  PY --> CB : 结果 + 降级标注
end
CB --> 科研人员 : 结果 + 后端标识 + 产物引用
@enduml
```

#### 5.6.3 异常场景

1. **原生内核缺失**
   a. 触发条件：`science_native` 可执行文件不存在或版本不匹配。
   b. 系统行为：回退 Python 后端，记录 `native_missing`，并在 Run 快照标注降级。
   c. 用户感知：结果可用，提示「原生内核未启用，已使用 Python 后端」。
2. **原生内核执行失败**
   a. 触发条件：CLI 非零退出或输出非法 JSON。
   b. 系统行为：保留 stderr 摘要，按配置决定重试或回退，重试不超过 1 次。
   c. 用户感知：`native_exec_failed`，附错误摘要与建议动作。
3. **数值交叉校验超差**
   a. 触发条件：10 组基准中任一相对误差 >1e-9。
   b. 系统行为：拒绝将该后端标记为可用，输出超差项与参考值。
   c. 用户感知：`numeric_mismatch`，禁止在报告中使用该后端结果。
4. **原生进程超时**
   a. 触发条件：调用超过请求超时。
   b. 系统行为：终止进程并回收临时文件，不污染会话状态。
   c. 用户感知：`native_timeout`。

---

## 6. 数据约束

### 6.1 KernelSession（内核会话）

1. **sessionId**：必填，全局唯一，创建后不可变。
2. **owner**：必填，绑定调用者身份，禁止跨用户复用。
3. **language**：必填，取值 `python`、`r`。
4. **state**：必填，枚举 `creating`、`ready`、`busy`、`crashed`、`closed`。
5. **envLockRef**：会话建立后必填。
6. **createdAt / lastUsedAt**：必填，ISO-8601；`lastUsedAt` 用于空闲回收。

### 6.2 EnvLock（依赖锁）

1. **language / pythonVersion**：必填，版本号精确到修订。
2. **packages**：必填，元素含 `name`、`version`，按名称升序排列后作为 EnvLock 的组成部分参与哈希。
3. **platform**：必填，包含操作系统与架构。
4. **envFingerprint**：必填，SHA-256，定义为**整个 EnvLock**（含 pythonVersion、packages、platform、source）的 canonical 哈希；只哈希 packages 会漏检解释器版本变化。
5. **source**：必填，声明依赖来源（离线目录或内网镜像标识）。

### 6.3 DataProfile（数据画像）

1. **path**：必填，必须位于允许根目录内。
2. **format**：必填，取值 `csv`、`parquet`、`hdf5`、`netcdf`。
3. **rows**：必填，非负整数；流式统计。
4. **columns**：必填，每列含名称、类型、缺失率（0~1）。
5. **sample**：可选，最多 20 行样例，敏感列按策略脱敏。
6. **profiledAt**：必填，ISO-8601。

### 6.4 KernelExecRequest / ExecResult

1. **code**：必填，长度 1~100000 字符。
2. **timeoutMs**：可选，缺省 600000，范围 1000~3600000。
3. **exitCode**：必填，整数；非 0 时 `stderr` 不得为空。
4. **artifacts**：可选，元素为 ArtifactRef，必须带 `hash`。
5. **envLock**：必填，执行结果的组成部分。

### 6.5 JobSpec（调度作业）

1. **backend**：必填，取值 `local`、`slurm`。
2. **command**：必填，非空；禁止交互式命令。
3. **resources**：必填，含 `cpu`、`memoryMb`、`wallTimeSec`，均不得超过配置上限。
4. **inputs**：可选，路径必须位于允许根目录内。

### 6.6 ScienceNativeResult（原生内核结果，P2）

1. **backend**：必填，取值 `science_native`、`python`；降级时必须是 `python`。
2. **exitCode**：必填，整数；非 0 时 `stderrSummary` 不得为空。
3. **payload**：必填，结构化 JSON；统计结果须含方法、样本量与缺失值处理方式。
4. **artifacts**：可选，元素为 ArtifactRef，必须带 `hash`。
5. **durationMs**：必填，非负整数。
6. **numericCheck**：可选，含 `reference`、`tolerance`、`maxRelError`、`passed`；首次启用或升级时必填。
7. **envFingerprint**：必填，含原生内核版本与关键原生库版本。
8. **networkBlocked**：必填布尔值，必须为真。
