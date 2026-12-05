# 实验可复现证据链文档 Review（第四轮复核）

> 评审对象：`spec.md` / `design.md` / `tasks.md` 最新版
> 复核时间：2026-12-03 00:25（GMT+8）
> 评审性质：独立复核记录，不替代阶段文档，不改变 SDD 阶段状态
> 关联主工程：`../TEC-AGI-AI4S/SPECS_INDEX.md`、`../TEC-AGI-AI4S/review.md`

---

## 0. 结论

**本子系统文档已达标，可以进入编码阶段。**

第三轮遗留两项（章节编号、角色列）**都还没做完**。EL 的角色列改了 2 条（T-EL-17/18 → `python-l3`），其余 23 条未动。

**本轮新发现 2 处字段名不一致，集中在 EL 自己的两个核心模型上**（`ReplayReport` 与 `DiffReport`）——这两个模型是 AC1「差异报告为空」的判据载体，字段名必须先定死。

---

## 1. 第三轮问题闭环

| 编号 | 第三轮问题 | 本轮结果 | 证据 |
|---|---|---|---|
| P0-1 | `snapshotHash` 与 `runFingerprint` 双名 | **已闭环** | `spec.md:387` 用 `runFingerprint`，`design.md:118` 用 `runFingerprint`，`tasks.md:23/76` 用 `runFingerprint`。全库 `snapshotHash` 已清零。 |
| P0-2 | 章节编号二义 | **未闭环**（已登记为 code 前收尾） | `design.md` 仍是 `:10` 「一、」+ `:50` 「二、」+ `:124` 「1. 设计概述」… `:195` 「10. 附录」双套。主工程 `:205` 已登记。 |
| P0-3 | 任务角色与 Python 服务端错配 | **部分闭环** | T-EL-17/18（PDF/LaTeX）已改 `python-l3` ✓；新增 `:44` 执行角色映射表 ✓；但**其余 23 条表格角色列仍是旧值**。25 条分布：`cangjie-coder` 17 / `主控` 5 / `python-l3` 2 / `web-coder` 1。 |
| P1-1 | canonical 规则未固定 | **已闭环** | `spec.md:387`「canonical 规则固定为『键升序、UTF-8、无多余空白』」。 |
| P1-2 | 错误码映射缺失 | **已闭环**（主工程侧） | 主工程 `:127-132` 收录 EL 全部 6 个字符串码 `snapshot_invalid` / `permission_denied` / `run_not_found` / `env_mismatch` / `data_missing` / `render_fallback`，含 HTTP 映射。 |
| P1-3 | 修订记录未登记 | **已闭环** | `tasks.md:199` 已登记本轮（「按 R2 修订：容差统一…降级文案固定」）。 |

**SDD 契约**：重跑校验，`spec` / `design` / `task` 三份全部 `missing=[] placeholders=[]`（chars 9401 / 6133 / 6719）。

**闸口**：主工程 `:44` 已确认 `research/spec 已 confirm（2026-12-03）；design 待确权`，`status=design`。

---

## 2. 本轮新发现的问题

### 2.1 P1：`ReplayReport` 字段名不一致（主工程侧修，本子系统最需要关注）

主工程 `:94` IF-03b 冻结响应：

```json
{"code":0,"data":{"originalRunId":"uuid","replayRunId":"uuid","consistency":"consistent","diffSummary":{"scalars":0,"tables":0,"images":0,"proofStatus":"consistent"}}}
```

本子系统 `spec.md:401-404`：

| # | spec 字段 | 冻结包字段 | 状态 |
|---|---|---|---|
| 1 | `sourceRunId` | `originalRunId` | ❌ 名字不同 |
| 2 | `replayRunId` | `replayRunId` | ✓ |
| 3 | **`verdict`**（取值 `consistent`/`inconsistent`/`partial`） | **`consistency`**（取值 `consistent`） | ❌ **名字不同 + 枚举不完整** |
| 4 | **`items`**（每项含维度、字段路径、一致性判定、旧值、新值） | **`diffSummary`**（四个计数字段） | ❌ **结构完全不同** |
| 5 | **`envHashBefore`** | 无 | ❌ 缺失 |
| 6 | **`envHashAfter`** | 无 | ❌ 缺失 |

**6 个字段里 5 个对不上，而且 `items` 与 `diffSummary` 不是同一类东西**：
- spec 的 `items` 是**逐项明细**（字段路径 + 旧值 + 新值 + 判定），这才是「不一致项必须可定位」（`spec.md:155` REQ-EL-005）所要求的；
- 冻结包的 `diffSummary` 只是**四个计数**（scalars/tables/images/proofStatus 各差了几个）。

**冻结包没有逐项明细，就无法定位不一致**。而 EL 的设计目标恰恰是「不一致项必须可定位」。

**另外 `envHashBefore` / `envHashAfter` 缺失很关键**：这两字段（`spec.md:404`「用于环境一致性证明」）是"环境没变"的**客观证据**。没有它，评委问"你怎么证明复跑用的是同一个环境"就没有答案。

**修法**：主工程 `:94` 的 IF-03b 响应改为 spec 的字段集：
```json
{"code":0,"data":{"sourceRunId":"uuid","replayRunId":"uuid","verdict":"consistent","items":[{"dimension":"params","path":"alpha","consistent":true,"expected":0.05,"actual":0.05}],"envHashBefore":"sha256:...","envHashAfter":"sha256:..."}}
```

### 2.2 P1：`DiffReport` 字段名不一致（主工程侧修）

主工程 `:95` IF-03c 冻结响应：

```json
{"code":0,"data":{"a":"uuid","b":"uuid","consistent":true,"items":[{"path":"metrics.r2","expected":0.91,"actual":0.91,"delta":0}]}}
```

本子系统 `spec.md:408-410`：

| # | spec 字段 | 冻结包字段 | 状态 |
|---|---|---|---|
| 1 | `runA` | `a` | ❌ |
| 2 | `runB` | `b` | ❌ |
| 3 | **`dimensions`**（固定五维，每维至少一个条目） | **`consistent`**（单个布尔） | ❌ **语义完全不同** |
| 4 | **`generatedAt`**（ISO-8601） | 无 | ❌ 缺失 |
| 5 | — | `items[{path,expected,actual,delta}]` | ⚠️ spec 未定义条目结构 |

**`spec.md:253` 的业务规则第 1 条写得很硬**：「五维固定：参数、环境、数据、结果、证明。**验收条件：缺少任一维度 → 视为实现缺陷**」。

而冻结包的 `consistent` 只是一个总体布尔，**没有五维的维度标识**。实现方照冻结包写，EL 的五维差异能力直接不存在，**`spec.md:253` 的验收条件无法满足**。

**修法**：主工程 `:95` 改为：
```json
{"code":0,"data":{"runA":"uuid","runB":"uuid","dimensions":[{"name":"params","consistent":true,"items":[]},{"name":"env","consistent":true,"items":[]},{"name":"data","consistent":true,"items":[]},{"name":"result","consistent":true,"items":[]},{"name":"proof","consistent":true,"items":[]}],"generatedAt":"2026-12-03T10:00:00Z"}}
```

### 2.3 P1：`ExportArtifact` 的字段名也有偏差（主工程侧修）

主工程 `:96` IF-03d 冻结响应：

```json
{"code":0,"data":{"artifactId":"art_2","path":"exports/run.pdf","hash":"sha256:...","mime":"application/pdf","degraded":false,"notices":[]}}
```

本子系统 `spec.md:414-417`：

| # | spec 字段 | 冻结包字段 | 状态 |
|---|---|---|---|
| 1 | `runId` | 无 | ❌ 缺失（**导出产物必须能追到 Run**） |
| 2 | `format`（`genui`/`pdf`/`latex`/`audit`） | 无 | ❌ 缺失 |
| 3 | `artifactRef`（含内容哈希与大小） | 拆成 `artifactId`/`path`/`hash`（**无大小**） | ⚠️ 结构不同 + 缺 `size` |
| 4 | `redacted`（必填布尔；为假时须给未脱敏字段清单） | 无 | ❌ **缺失，脱敏状态无处体现** |
| 5 | `degradedNotice`（降级时必填，须出现在首页） | 拆成 `degraded` + `notices` | ⚠️ 结构不同 |

**`redacted` 缺失最要紧**。`spec.md:318` 的业务规则第 3 条：「脱敏强制：绝对路径替换为逻辑名；疑似密钥字符串打码。**验收条件：扫描导出文本 → 无绝对路径**」。而 `spec.md:416` 明确 `redacted` 是必填布尔，「为假时必须给出未脱敏字段清单」。

**没有 `redacted` 字段，导出链路就没人能证明它做过脱敏。** 这是安全相关的必填项，不是可选元数据。

另外 `runId` 缺失也很实际——导出产物写进产物表（`design.md:91`），**没有 runId 就查不出这个产物属于哪次实验**。

**修法**：主工程 `:96` 改为 spec 的字段集。

### 2.4 P1：角色列 25 条里 23 条未改

| 任务 | 表内 | `design.md:62-66` 实际模块 |
|---|---|---|
| T-EL-03 Run 快照 schema | `cangjie-coder` | `run_service.py`（Python） |
| T-EL-04 五要素校验 | `cangjie-coder` | `run_service.py` |
| T-EL-05 Run 创建接口 | `cangjie-coder` | `run_service.py` |
| T-EL-06 状态机 | `cangjie-coder` | `run_service.py` |
| T-EL-07 查询接口与分页 | `cangjie-coder` | `run_service.py` |
| T-EL-08 复跑编排 | `cangjie-coder` | `replay_service.py`（Python） |
| T-EL-09 一致性判定 | `cangjie-coder` | `replay_service.py` |
| T-EL-10 复跑接口 | `cangjie-coder` | `replay_service.py` |
| T-EL-11 五维差异引擎 | `cangjie-coder` | `diff_engine.py`（Python） |
| T-EL-13 审计包组装 | `cangjie-coder` | `export_service.py`（Python） |
| T-EL-15 ReportModel | `cangjie-coder` | `export_service.py` |
| T-EL-19 脱敏器 | `cangjie-coder` | `redactor.py`（Python） |
| T-EL-20 降级声明 | `cangjie-coder` | `export_service.py` |
| T-EL-16 GenUI 报告卡片 | `web-coder` ✓ | TypeScript |
| T-EL-17/18 PDF / LaTeX | `python-l3` ✓ | `export_service.py` |
| T-EL-14 审计事件写入 | `cangjie-coder` | 宿主执行证据通道（仓颉）✓ |
| T-EL-21 权限校验 | `cangjie-coder` ✓ | 宿主权限系统 |

**T-EL-09「一致性判定」尤其要注意**——它是 `design.md:120` 三层判据（相对 1e-6 + 绝对 1e-9 + 结构一致 + 证明状态严格一致）的实现处，**是 AC1 的判据核心**。派给仓颉 agent 会写错地方。

### 2.5 P1：章节编号二义

同 LV / CB。EL 的特点是 `tasks.md` 引用了 `§2.1`（实现模型）、`§2.2`（接口设计）、`§3.1`~`§3.4`（Run/复跑/差异/导出服务）、`§10`（附录）。

**加一行锚点说明即可**（同 LV review §2.2）。

### 2.6 P2：`spec.md:387` 序号重复

该行 `runFingerprint` 编为「2.」，紧接着 `:388` 的 `projectId` 又编为「2.」——列表序号错乱（`1,2,2,3,4...`）。小问题，但正式文档里会被看到。

### 2.7 P2：修订记录与变更历史

- `tasks.md:199` 已登记本轮 ✓
- `design.md:201` §10.2 变更历史仍是 v1.0（2026-12-01），累积 4 轮未记
- `spec.md` 无修订记录区块（模板如此，可接受）

---

## 3. 做得好、应保留的地方

1. **§2.7 差异容差的三层判据**（`design.md:120`）——「标量相对误差 ≤1e-6 且绝对误差 ≤1e-9；表格要求列名与行数一致、逐单元格按标量规则；图像要求分辨率一致；**证明状态（`proved/failed/timeout/toolchain_missing`）必须完全一致，不可容差**」。

   **最后半句是整个工程最专业的一句话。** 数值可以容差，**证明状态不能容差**——"上次证明了，这次没证明"绝不能算"一致"。

2. **§2.7 复跑不覆盖原 Run**（`design.md:119`）——「生成新的 `replayRunId`，保留 `originalRunId`；`DiffReport` 比较 `originalRunId` 与 `replayRunId`，不把复跑结果覆盖原 Run」。**保留原始证据、不破坏不可变性**，这是审计链的基本要求。

3. **§2.7 固定降级文案**（`design.md:122`）——「本 Run 未执行 Lean 证明验证」「本 Run 的 Crossref 校验降级为本地缓存」「本 Run 的差异超过设定容差」三者之一或组合。**降级必须显式到读者眼前，不允许藏在字段里。**

4. **§2.6 防回退约束**（`design.md:109-111`）——「禁止：把 `failed`/`timeout` 的证明状态在报告中显示为通过」。**这是防学术不端的底线**，写进 design 而不是只写进 PPT，说明工程上认真。

5. **`spec.md:44-62` 领域术语定义**——Run / 快照 / 复跑 / 差异报告 / 证据链 / 降级，六个术语每个都有明确定义。**评审时评委能快速建立心智模型**，这是 spec 质量的标志。

6. **§5.1.3 并发重复创建的幂等设计**（`spec.md:202-205`）——「同一目标在 5 秒内重复提交 → 按幂等键返回首次 `runId`」。LLM 场景下重复提交是常态，**这个设计非常贴近真实使用**。

7. **§5.2.3 数据缺失时的降级路径**（`spec.md:240-243`）——「数据路径不可读 → 标记 `data_missing`，允许跳过并使用原结果做只读比对 → 明示『仅比对，未重算』」。**区分"重算"和"只比对"**，这在科研场景里是严肃的诚信问题。

8. **`spec.md:39` 职责边界写得非常克制**——「不复制原始数据」。数据留在原处、只存引用与画像，**既省存储又避免数据涉密风险**。

9. **`design.md:67` 插件无 DB 凭据**——「插件不直接写数据库；产物流经宿主既有 CRUD API 写入 `long_running_task_artifact`（宿主不新增代码），保持『插件无 DB 凭据』的安全边界」。**这条是插件轨安全模型的核心，别在实现时为了省事绕过。**

---

## 4. 门禁判定

| 项 | 状态 |
|---|---|
| 事实准确性 | ✅ 通过 |
| SDD 契约 | ✅ 通过 |
| 主工程接口对齐 | ✅ 方法名/状态/错误码体系对齐；**字段名三处偏差（§2.1/§2.2/§2.3）** |
| 内部一致性 | ⚠️ 章节编号二义；`spec.md:387` 序号重复 |
| 调度依据准确性 | ⚠️ 角色列 25 条里 23 条未改（§2.4） |
| 闸口 | ✅ spec 已人工 confirm，design 待确权（流程性） |

**本子系统判定：可以进入编码阶段。** 但 §2.1~§2.3 这三处字段名**建议在动手写 EL 之前定死**——它们是 EL 自己的三个核心输出模型，改起来只动本子系统，但**下游 RS 的评分卡要读 Run 快照、CB 的产物要挂 Run**，字段名反复改会波及三方。

---

## 5. 编码阶段的提醒

1. **别用 DB 直连，用宿主 CRUD API**。`design.md:72`「插件不持有数据库凭据，统一经宿主既有 CRUD API 读写产物表」。**不要为了省事写 DAO 直连**——那会破坏整个插件轨的安全模型。

2. **canonical 序列化方式必须先固定**。`spec.md:387` 公式是 `sha256(canonical(params) + dataVersion + envFingerprint + codeCommit + seed)`，canonical 规则已定为「键升序、UTF-8、无多余空白」。**注意公式里是 `dataVersion` / `envFingerprint`，但 `spec.md:391-392` 的字段是 `envLockRef` / `dataRefs[]`**——**这几个名字的对应关系要在实现前明确**（`dataVersion` = dataRefs 的 hash 聚合？`envFingerprint` = envLockRef 的值？）。

3. **容差是"相对 AND 绝对"两个条件同时满足**，不是二选一。`design.md:120`「相对误差 ≤1e-6 **且** 绝对误差 ≤1e-9」。实现时别写成 OR——这会让小数值结果被绝对容差放过去。

4. **证明状态比对要单独写一条断言**，不能混进"结构一致性"里。`design.md:120` 明确「证明状态必须完全一致，不可容差」。

5. **降级 Run 的报告首页必须真的插声明**。`tasks.md:155` 的验收是「构造降级 Run，**三形态首页均含声明**」。**三种导出形态都要查一遍**——PDF 容易漏，LaTeX 模板最容易漏。

6. **导出走异步**。`spec.md:307-309`「导出超时 → 转为异步任务并通知下载」。PDF 30 秒上限在 10 张图时很紧，**异步 + 通知是必须的**，别做同步阻塞。

7. **`env_mismatch` 拒绝复跑要给出差异包**。`spec.md:239`「拒绝执行，列出差异包」。评委很可能当场升级一个依赖再点复跑，**差异包的可读性决定这个演示是加分还是减分**。

8. **权限策略要选一种写死**。`tasks.md:95` 的验收写「非成员查询返回**空集或 403**（按项目策略）」——**两可表述会让实现和测试对不上**。建议明确选 403（`spec.md:351`「非成员查询 → 403」），并把 tasks 的验收改成单一口径。

9. **`degraded` 要落到位**。`spec.md:396`「`degraded` 必填布尔值；为真时必须提供 `degradedReason`」。**不是可选字段**——它是"这条证据链哪里不完整"的唯一指示器。
