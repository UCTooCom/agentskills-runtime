# 科学计算与数据互操作桥文档 Review（第四轮复核）

> 评审对象：`spec.md` / `design.md` / `tasks.md` 最新版
> 复核时间：2026-12-03 00:25（GMT+8）
> 评审性质：独立复核记录，不替代阶段文档，不改变 SDD 阶段状态
> 关联主工程：`../TEC-AGI-AI4S/SPECS_INDEX.md`、`../TEC-AGI-AI4S/review.md`

---

## 0. 结论

**本子系统文档已达标，可以进入编码阶段。**

第三轮遗留的两项（章节编号、角色列）**都还没做完**，但都不影响正确性。

本轮**新发现两处字段名偏差**（`DataProfile` 与 `EnvLock`），在主工程侧修；本子系统侧只需注意 `EnvLock.hash` 与 `envFingerprint` 的双名问题。

---

## 1. 第三轮问题闭环

| 编号 | 第三轮问题 | 本轮结果 | 证据 |
|---|---|---|---|
| P0-1 | 冻结包方法名与本子系统 design 对不上 | **已闭环** | 主工程 `:88` IF-02a = `kernel.create/exec`，请求字段 `requirementsRef`（与 `design.md:86` 一致）；`:89` IF-02b = `data.inspect`（`:89`）；`:90` IF-02c = `env.lock`（`:90`）；`:91` IF-02d = `job.submit`（`:92`）；`:92` IF-02e = `plot.render`（`:91`）。**5/5 全对上**，旧名 `compute.session.create` 与 `envLockRef`+`ttlSec` 已清除。 |
| P0-2 | §3 接口表状态与 §3.1 矛盾 | **已闭环** | 主工程 `:61-65` 5 行全部「已冻结（2026-12-03）/生效」。 |
| P0-3 | 错误码映射缺失 | **已闭环**（主工程侧） | 主工程 `:116-126` 收录 CB 全部 11 个数字码 `-32010`~`-32020`，含 HTTP 映射。**但 CB spec 里的 `dependency_missing` / `insufficient_sample` / `native_missing` 三个码未收录**（见 §2.4）。 |
| P1-1 | `kernel.create` 无归属 | **已闭环** | 主工程 `:61` IF-02a 改为 `science.kernel.create/exec()`，路径列「L3 `kernel.create` + `kernel.exec`」。**会话创建正式进入契约。** |
| P1-2 | 章节编号二义 | **未闭环**（已登记为 code 前收尾） | `design.md` 仍是 `:10` 「一、」+ `:60` 「二、」+ `:141` 「1. 设计概述」… `:232` 「10. 附录」双套。主工程 `:205` 已登记。 |
| P1-3 | 任务角色列未逐行改 | **未闭环** | 28 条任务：`cangjie-coder` 18 / `主控` 10。**完全没动。** |
| P2-1 | `design.md` 变更历史只有 v1.0 | **未闭环** | 累积 4 轮未记。 |

**SDD 契约**：重跑校验，`spec` / `design` / `task` 三份全部 `missing=[] placeholders=[]`（chars 11957 / 7943 / 7426）。

**闸口**：主工程 `:43` 已确认 `research/spec 已 confirm（2026-12-03）；design 待确权`，`status=design`。

---

## 2. 本轮新发现 / 需关注的问题

### 2.1 P1：`DataProfile` 字段名偏差（主工程侧修）

| | 主工程 `:89` IF-02b 冻结样例 | 本子系统 `spec.md:427-434` |
|---|---|---|
| 行数 | `rows` | `rows` ✓ |
| 列信息 | `cols` + `dtypes{x:"float64"}` + `missing{x:0}` **三字段拆开** | `columns`（**每列含名称、类型、缺失率 0~1**，一个字段装全部） |
| 样例 | `sample` | `sample`（最多 20 行）✓ |
| 路径 | 无 | `path`（必填，须在允许根目录内） |
| 格式 | `format`（在请求里） | `format` ✓ |
| 画像时间 | 无 | `profiledAt`（必填，ISO-8601） |

**方向相反**：spec 是「一列一个对象（`columns` 数组，缺失率内嵌）」，冻结包是「三个平行 map（`cols` / `dtypes` / `missing`）」。

**冻结包那种拆法有个实际代价**：`dtypes` 和 `missing` 是两个按列名索引的 map，**列名重复或含特殊字符时对不上**，而且两个 map 必须严格同步增删。spec 的 `columns` 数组天然没有这个问题。

**修法**：主工程 `:89` 改用 spec 的 `columns` 数组形态（或明确两者的转换规则，并规定以哪个为准）。

### 2.2 P1：`EnvLock` 的 `hash` vs `envFingerprint` 双名（本子系统侧 + 主工程侧）

三处用了同一个值但名字不同：

| 位置 | 名字 |
|---|---|
| 本子系统 `spec.md:424` | **`hash`**：「必填，SHA-256；相同输入必须得到相同哈希」 |
| 本子系统 `design.md:136` | **`envFingerprint`**：「`envFingerprint = sha256(canonical(EnvLock))`」 |
| 主工程 `:90` IF-02c 冻结样例 | **`envFingerprint`** |
| `EL spec.md:387` runFingerprint 公式 | 用 **`envFingerprint`** |
| `EL design.md:137` | 「Run 快照保存 `envFingerprint`」 |

**这不是笔误级的差异**：`design.md:136` 定义的 `envFingerprint = sha256(canonical(EnvLock))` 是**对 EnvLock 整体**的指纹，而 `spec.md:424` 的 `hash` 读起来像是**对 packages 列表**的哈希（因为 `:422` 说「`packages` 必填，元素含 `name`、`version`，按名称升序排列后**参与哈希**」）。

**两种解读会导致完全不同的实现**：
- 解读 A（spec）：`hash` = packages 列表的哈希
- 解读 B（design）：`envFingerprint` = 整个 EnvLock（含 platform、source、interpreterVersion）的哈希

而 EL 的复跑校验（`design.md:137`）要比对的是 `envFingerprint`，**必须是整个 EnvLock 的哈希**，否则 interpreter 版本变了但 packages 没变时会误判为"环境一致"。

**修法**：统一为 `envFingerprint`，语义定义为「整个 EnvLock 的 canonical 哈希」；改 `spec.md:424` 的 `hash` → `envFingerprint`，并明确 `packages` 是被哈希的**组成部分之一**而非哈希对象本身。同时 `spec.md:421` 的 `interpreterVersion` 与 `design.md:136` 的 `pythonVersion` 也应统一（见 §2.3）。

### 2.3 P2：`EnvLock` 与 `DataProfile` 的其余字段偏差

| 模型 | 冻结包 | spec §6 | design |
|---|---|---|---|
| `EnvLock` | `pythonVersion` | `language` + `interpreterVersion`（两个字段） | `pythonVersion`（一个字段） |
| `EnvLock.packages` | `[{name,version,sha256}]` | `[{name,version}]` | `[{name,version,source,sha256}]` |
| `EnvLock` | `wheelCachePath` | 无 | 有 |
| `EnvLock` | 无 `source` | **`source`**（必填，声明依赖来源） | `source`（在 packages 里） |
| `DataProfile` | 无 `path`/`format`/`profiledAt` | 有 | — |

**注意 `source` 这个字段位置不一致**：spec 里是 EnvLock 的顶层字段（依赖来源：离线目录或内网镜像标识），design 里在每个 package 上。**这两处不冲突（可以都留），但要说清哪个是权威**。

`packages` 的 `sha256` 也不一致：冻结包和 design 都有，spec 没有。**建议 spec 补上 `sha256`**——依赖锁没有包哈希，就无法验证 wheel 没被篡改。

### 2.4 P2：CB 侧三个错误码未进 §3.2

主工程 §3.2 收录了 CB 的 11 个数字码，但 CB `spec.md` 里还有三个字符串码没进：

| 码 | 位置 | 含义 |
|---|---|---|
| `dependency_missing` | `spec.md:237` | 依赖缺失 + 包名列表 |
| `insufficient_sample` | `spec.md:307` | 样本量不足 + 最小样本量 |
| `native_missing` | `spec.md:391` | 原生内核缺失，降级 Python |

**修法**：主工程 §3.2 补这三行。注意 `dependency_missing` 与 §3.2 已有的 `-32010 runtime_missing`（Python 运行时缺失）**语义相近但不同**——前者是"包没装"，后者是"解释器没装"，别混成一行。

### 2.5 P2：`not_ready` 未进 §3.2

`tasks.md:75` 的验收写「安装后 `kernel.create` 以外的方法返回 `not_ready`，`descriptor` 正常」。这个码未在 §3.2 出现。

**修法**：补一行 `- | not_ready | 503 | 插件未就绪 | CB`。

### 2.6 P1：章节编号二义与任务角色列（第三轮遗留，未做完）

**章节编号**：本子系统的特殊之处是 `§2.8`（EnvLock 与演示数据基线）**只存在于前半段**，而 tasks 引用了它（T-CB 系列）。后半段 `## 2. 系统架构` 下没有 2.8，读者容易困惑。**加一行锚点说明即可**（同 LV review §2.2 的建议）。

**角色列**：28 条全部未改，`cangjie-coder` 18 / `主控` 10。按 `design.md:73-79`：

| 模块 | 语言 | 对应任务（推测） |
|---|---|---|
| `kernel_server.py` 会话池/队列/超时 | Python | T-CB 会话与执行系列 |
| `data_service.py` 四格式分块画像 | Python | T-CB 数据画像系列 |
| `env_service.py` 依赖解析 + 哈希 | Python | T-CB 依赖锁系列 |
| `plot_service.py` 图像 + 结构化描述 | Python | T-CB 绘图系列 |
| `job_service.py` local/slurm 后端 | Python | T-CB 调度系列 |

**`env_service.py` 尤其要注意**——它产出 `EnvLock`，而 EnvLock 的字段名现在有两套（§2.2）。派活前把字段名定死，比派活后再改便宜得多。

### 2.7 P2：修订记录未登记本轮

`tasks.md` 修订记录末行仍是「2026-12-02 | 4 | 第二轮独立评审」；`design.md:238` §10.2 仍是 v1.0。主工程 §8 已到 v1.8，子系统未同步。

---

## 3. 做得好、应保留的地方

1. **§1.4 复用结论给了具体比例与理由**（`design.md:45`「复用率约 60%。核心新增集中在 `skills/compute-bridge/` 的 L3 插件与适配器；**宿主零代码改动**」）。**有数字、有理由、有边界**，比只写"充分复用"可信得多。

2. **§1.3 复用不成立论证**（`design.md:36-41`）——逐项说明为什么不能复用既有能力：「`python_execute` 每次都是新进程，变量不保留，语义不可复用」「既有工具无依赖求解与快照模型」「运行时无任何结构化数据解析能力」。**这一段是评审时最容易被追问的地方，写清楚了就能挡住。**

3. **§2.8 演示数据基线**（`design.md:138`）——固定数据集快照 + SHA256 + 期望统计值 + 容差 + 离线包路径。**AC5 的判据从此是客观的**，不靠"我跑出来大概是这样"。这是可复现性的地基。

4. **§2.6 防回退约束**（`design.md:115-121`）——「禁止：无 EnvLock 执行」「禁止：路径越界读取」「禁止：后端不可用时静默降级」，每条配判据。特别是最后一条：**静默降级是科研场景的毒**，降级必须显式。

5. **§3.2 网络阻断方案**（`design.md:174-175`）——「执行前注入 `sitecustomize`，拦截 `socket.connect` 与 `urllib` 出站」。**具体到实现机制**，不是"加个防火墙"。这条在信创/自主可控的评委会上是加分项。

6. **§2.8 EnvLock schema 带 sha256**（`design.md:136`）——每个包都记 source + sha256。**但 spec 没同步补上（见 §2.3），要以 design 为准补进 spec。**

7. **§1.5 原生内核 P2 判定**（`design.md:49-58`）——「该库为 executable + `bin-dependencies`，依赖 OpenBLAS/LAPACKE/matplot++/gnuplot；直接进 `libs/` 会把原生工具链变成所有宿主构建者的强制前置条件」。**这段论证非常专业**：不是简单说"暂缓"，而是讲清楚"为什么现在做会伤害谁"。**这份克制本身是加分项**——评委能看出你懂工程取舍。

8. **§2.2 幂等设计**（`design.md:95-96`）——`kernel.exec` 不幂等但用递增 `seq` 防重；`data.inspect` / `env.lock` 按内容哈希缓存 10 分钟。**把"不幂等"这个坑正面处理了**，而不是装作不存在。

9. **§2.7 原生内核交叉校验**（`design.md:131`）——10 组基准 + 阈值 1e-9 + CI 与首次启用时执行。虽然 P2 暂缓，但**这个设计说明你打算怎么保证数值一致性**，评审时值得讲。

---

## 4. 门禁判定

| 项 | 状态 |
|---|---|
| 事实准确性 | ✅ 通过 |
| SDD 契约 | ✅ 通过 |
| 主工程接口对齐 | ✅ 方法名/状态/错误码体系对齐；**字段名有两处偏差（§2.1 / §2.2）** |
| 内部一致性 | ⚠️ 章节编号二义；`hash` vs `envFingerprint` 双名 |
| 调度依据准确性 | ⚠️ 角色列未改（§2.6） |
| 闸口 | ✅ spec 已人工 confirm，design 待确权（流程性） |

**本子系统判定：可以进入编码阶段。** 但建议在派活前先定死 `EnvLock` 的字段名（§2.2）——**这是 CB 与 EL 之间的共享数据模型，两边都靠它**，名字不定死，联调时必返工。

---

## 5. 编码阶段的提醒

1. **`EnvLock` 字段名先定死再动手**（§2.2）。`envFingerprint` 必须是对**整个 EnvLock** 的 canonical 哈希，包含 interpreter 版本、packages、platform、source。**只哈希 packages 的话，Python 3.11 换成 3.12 会漏检。**

2. **会话池是本子系统的核心难点**。`design.md:168-170`：每会话一个 `subprocess.Popen`，带长度前缀 JSON 协议；执行队列串行化；`seq` 单调递增；崩溃检测 `poll()` 非空即置 `crashed`，下次执行前重建。**串行执行 + 崩溃重建**这两条都要有测试覆盖，别只测正常路径。

3. **`kernel.exec` 的 `seq` 回放机制要真的实现**（`design.md:95`「重复 `seq` 直接返回上次结果」）。演示时 LLM 重试一次，环形缓冲（最近 50 条）能救场；不实现就是重复算一遍。

4. **网络阻断要测真断网**。`design.md:175` 的 `sitecustomize` 注入方案，在有 sitecustomize 冲突的 Python 环境里可能不生效。**演示机先验证一次**，别等现场。

5. **大数据分块读要有进度**。`design.md:179` CSV 分块 + Welford 在线方差；`:220` 画像分块 64 MB。AC5 要求 ≥100MB 数据，**跑一次 1GB 要多久必须赛前实测**（`design.md:145` 目标「60 秒内完成 1 GB 数据的结构画像」）。

6. **`plot.render` 采样上限 10000 点要标注降级**（`design.md:220`）。评委看曲线图时，如果有降采样，**要在图上标出来**——科研场景里静默降采样是硬伤。

7. **SLURM 后端是加分项不是必选项**。`design.md:112` 闸口二要求「首次使用 SLURM 后端须人工验证 `sbatch/squeue` 连通性」。决赛现场大概率是本地执行，**别把演示押在 SLURM 上**。

8. **`science_native` 一行代码都别写**。`design.md:58`「未达标前保持 `backend=python`，不写任何原生适配代码」。P2 未启动。
