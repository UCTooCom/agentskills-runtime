# TEC-AGI-AI4S 主工程文档 Review（第四轮复核）

> 评审对象：`specs/TEC-AGI-AI4S/` 主工程账本及 4 个子系统文档
> 复核时间：2026-12-03 00:25（GMT+8）
> 评审性质：独立复核记录，不替代 `research.md` / `spec.md` / `design.md` / `tasks.md`，不改变 SDD 阶段状态
> 基准：SDD 技能规范、`stage_contracts.json`、大工程拆分规范、TEC-AGI 决赛材料、BP 定稿、BP v2、工信部申报书与答辩 PPT、仓颉创新赛提交模板、当前源码与 DDL

---

## 0. 一句话结论

**第三轮的 3 个 P0 已全部实质闭环，18 条 IF 样例与错误码映射表真实落地。文档侧已无阻断性问题，可以进入编码阶段。**

但本轮**新发现 4 处 P1 字段名不一致**——都是同一个模式：**冻结包（主工程 §3.1）里的字段名，和子系统 spec §6 数据模型里的字段名对不上**。这类问题不阻塞开工，但会在编码第一天就暴露，属于"现在改 10 分钟、以后改要动两个文件"的类型。

**门禁判定：达到进入编码阶段要求。** 建议开工前顺手做 §4.1 的 6 件小事（约 1 小时）。

---

## 1. 第三轮 P0/P1 闭环情况

| 编号 | 第三轮问题 | 本轮结果 | 证据 |
|---|---|---|---|
| P0-1 | §3.1 冻结包方法名与子系统 design 对不上 | **已闭环** | `SPECS_INDEX.md:84` IF-01a = `verifier.descriptor`（请求 `{}`，与 LV `design.md:74` 一致）；`:85` IF-01b = `verifier.verify`；`:88` IF-02a = `kernel.create/exec`，请求字段 `requirementsRef`（与 CB `design.md:86` 一致）；`:98` IF-04a 请求/响应均为数组（与 RS `design.md:82` 一致）。旧名 `compute.session.create` / `lean.verify` / `envLockRef`+`ttlSec` 已全部清除。 |
| P0-2 | §3 接口表状态与 §3.1 矛盾 | **已闭环** | `:57-74` 18 行的「冻结日」全部为「已冻结（2026-12-03）」、「状态」全部为「生效」。`:76` 补充冻结说明。 |
| P0-3 | 错误码三套并存、缺映射 | **已闭环** | 新增 `:107-137` §3.2 错误码映射表，28 行，覆盖 LV 5 个数字码 + CB 11 个数字码 + EL 6 个字符串码 + RS 6 个字符串码，含「JSON-RPC 数字码 ↔ 字符串码 ↔ HTTP ↔ 含义 ↔ 来源」五列。 |
| P1-1 | `snapshotHash` 与 `runFingerprint` 双名 | **已闭环** | 全库 `snapshotHash` 已清零（仅 `:254` 修订记录里作为历史描述出现，正常）。`EL spec.md:387` 固定 canonical 规则「键升序、UTF-8、无多余空白」；`tasks.md:23/76` 同步。 |
| P1-2 | 4 份 tasks 角色列未逐行改 | **部分闭环** | EL 改了 2 条（T-EL-17/18 PDF/LaTeX → `python-l3`），并新增 `:44` 执行角色映射表；但**表格其余 23 条仍是旧值**。CB 28 条、LV 20 条、RS 27 条**完全没改**。详见 §2.1。 |
| P1-3 | 4 份 design 章节编号重复 | **未闭环**（已确认为非阻塞） | 4 个 design 仍是「一、二、」+「1. 设计概述…10. 附录」双套。已在 `:205` §5.3 登记为「待办（非阻塞，code 前完成）」。**这个判断我认同**，但见 §2.4 的一个前提条件。 |
| P1-4 | 4 份 spec 人工 confirm | **已闭环** | `:42-45` 4 个子系统 `status` 由 `spec` 改为 `design`，闸口「research/spec 已 confirm（2026-12-03）；design 待确权」；`:49` 当前阶段说明同步；`:204` §5.3 确认单登记「已完成（2026-12-03）」；§8 增 v1.8。 |
| P1-5 | CB `kernel.create` 无归属 | **已闭环** | `:61` IF-02a 改为 `science.kernel.create/exec()`，路径列写明「L3 `kernel.create` + `kernel.exec`」。**会话创建正式进入契约**。 |
| P1-6 | RS IF-04a 单条 vs 批量、三态未体现 | **已闭环** | `:98` IF-04a 请求 `[{"doi":...,"expected":{...}}]` 数组、响应 `[{"verdict":"verified","fields":{...}}]` 数组，且 `fields` 逐字段给出 `title/authors/year/journal` 匹配状态，三态可推导。 |

**小结：第三轮 8 项问题，6 项完全闭环、1 项部分闭环、1 项按非阻塞延后。**

---

## 2. 本轮新发现的问题

本轮的问题全部是同一个模式：**同一个数据模型，在冻结包和子系统 spec 里用了不同的字段名。**

### 2.1 P1-1：4 份 tasks 的角色列仍未逐行改（第三轮遗留，未做完）

我统计了实际分布：

| 子系统 | 任务数 | 实际角色分布 | 与设计实现的匹配度 |
|---|---|---|---|
| `lean-verification` | 20 | `cangjie-coder` 12 / `主控` 8 | ❌ `design.md:57-61` 的 `server.py` / `renderer.py` / `lean_runner.py` 全是 Python |
| `compute-bridge` | 28 | `cangjie-coder` 18 / `主控` 10 | ❌ `design.md:73-79` 的 5 个 `.py` 服务全是 Python |
| `experiment-ledger` | 25 | `cangjie-coder` 17 / `主控` 5 / `python-l3` 2 / `web-coder` 1 | ⚠️ 改了 2 条（T-EL-17/18），其余 23 条未动 |
| `research-skills` | 27 | `主控` 27 | ⚠️ 有映射表（`:50`），但表格未落 |

**这是四份文档里影响面最大的遗留项。** 理由：

- 子 agent 是按表格里的「负责子 agent」列派活的；
- LV 的 T-LV-06/07/08/09/10 和 CB 的全部 5 个服务模块，表格写 `cangjie-coder`，实际实现是 Python；
- RS 27 条全写 `主控`，等于**没有任何一条有明确执行者**——而 RS 的 `tasks.md:50` 明明写好了映射表（T-RS-03/04/06/08/09/10/11/14/15/24/25/26 → `python-l3`），只是没落进表格。

**修法**：把已有的映射表结果落进表格列。这是纯机械工作，RS 只需按 `:50` 的映射填 27 格。

**为什么仍算 P1 而不是 P0**：它不影响正确性，只影响派活。派活之前改就行。

### 2.2 P1-2：4 处字段名不一致（新增）

逐一比对 §3.1 冻结包与各子系统 `spec.md §6` 数据模型：

| # | 模型 | 冻结包（§3.1） | 子系统 spec §6 | 后果 |
|---|---|---|---|---|
| 1 | `ReplayReport`（IF-03b） | `originalRunId` / `replayRunId` / `consistency` / `diffSummary{scalars,tables,images,proofStatus}` | `EL spec.md:401-404`：`sourceRunId` / `replayRunId` / **`verdict`** / **`items`** / **`envHashBefore`** / **`envHashAfter`** | **6 个字段里 4 个对不上**，且 `consistency` vs `verdict` 是不同名字的同一概念 |
| 2 | `DiffReport`（IF-03c） | `a` / `b` / `consistent` / `items[{path,expected,actual,delta}]` | `EL spec.md:408-410`：`runA` / `runB` / **`dimensions`** / **`generatedAt`** | 字段名全不同；且 `a`/`b` 过于笼统，与 `runA`/`runB` 语义不等价 |
| 3 | `CitationVerdict`（IF-04a） | `doi` / `verdict` / `fields{title,authors,year,journal}` / `source` / `checkedAt` | `RS spec.md:514-518`：`refId` / **`status`** / **`checkedFields`** / **`mismatchDetail`** / **`offline`** | `verdict` vs `status`、无 `doi` 字段、`offline` 缺失（离线降级状态无处体现） |
| 4 | `VerifyRequest`（IF-01b） | `theoremId` / `templateId` / `source` / `dataBinding` / `timeoutMs` | `LV spec.md:321-326`：`runId` / `theoremId` / `templateId`+`templateVersion` / `params` / **`theoremSource`** / `timeoutMs` | `source` vs `theoremSource`；**`runId` 缺失**（spec 说必填）；**`params` 缺失**（spec 说必填且键集合须与模板 schema 一致）；`dataBinding` 在 spec 里根本不存在 |

**第 4 条最值得警惕。** LV `spec.md:321` 明确 `runId` 必填且「必须指向已存在的 Run」——这是 LV 与 EL 的关键耦合点（EL 建 Run → LV 验证 → 证明产物挂回 Run）。冻结包的 IF-01b 请求里**没有 `runId`**，实现方照冻结包写，LV 就不知道证明属于哪个 Run，EL 的「Run 详情可查看定理源码、证明状态与耗时」（L2 冒烟第 2 条）直接落空。

**修法**：以各子系统 `spec.md §6` 为准（那里字段定义最完整、约束最明确），把 §3.1 的样例字段名对齐过去。特别注意：
- IF-01b 补 `runId` 与 `params`（或明确 `dataBinding` 与 `params` 的关系——`params` 键集合须与模板 schema 一致，这条约束不能丢）；
- IF-03b/IF-03c 统一用 spec 的 `sourceRunId`/`verdict`/`items`/`envHashBefore`/`envHashAfter` 与 `runA`/`runB`/`dimensions`/`generatedAt`；
- IF-04a 补 `offline` 与 `status`（或明确 `verdict` ≡ `status`）。

### 2.3 P1-3：`DataProfile` 与 `EnvLock` 的字段名也有偏差（新增，影响较小）

| 模型 | 冻结包 | 子系统 spec §6 |
|---|---|---|
| `DataProfile`（IF-02b） | `rows` / `cols` / `dtypes` / `missing` / `sample` | `CB spec.md:429-434`：`path` / `format` / `rows` / **`columns`**（每列含名称、类型、缺失率）/ `sample` / **`profiledAt`** |
| `EnvLock`（IF-02c） | `pythonVersion` / `packages[{name,version,sha256}]` / `wheelCachePath` / `platform` / `envFingerprint` | `CB spec.md:421-425`：`language` / **`interpreterVersion`** / `packages[{name,version}]` / `platform` / **`hash`** / **`source`** |

两处偏差方向一致：**spec 用 `columns`（含缺失率）而冻结包拆成 `dtypes`+`missing`；spec 用 `hash` 而冻结包用 `envFingerprint`。**

其中 `envFingerprint` 这个名字值得单独说：它在 `CB design.md:136` 和 `EL design.md:118` 里都出现过（`envFingerprint = sha256(canonical(EnvLock))`），**是个有明确定义的独立概念**。但 `CB spec.md:424` 的 EnvLock 模型里它叫 `hash`。**同一个值两个名字**，而 `EL spec.md:387` 的 `runFingerprint` 公式里用的又是 `envFingerprint`。

**修法**：统一成一个名字。`envFingerprint` 更贴切（它是 EnvLock 的指纹，不是 EnvLock 本身），建议改 `CB spec.md:424` 的 `hash` → `envFingerprint`，并在 `CB spec.md:422` 的 packages 元素补 `sha256` 与 `source`（`design.md:136` 有定义）。

### 2.4 P1-4：design 章节编号——撰写方说"不影响接口与实现"，这个判断**部分成立，但有前提**

撰写方说「不影响接口与实现，已在 §5.3 登记为 code 前收尾项」。**接口层这个判断是对的**（§3.1 冻结包不依赖 design 的章节号）。

但有一个前提没被提到：**`tasks.md` 的「关联设计」列大量引用 `§2.1` / `§2.2` / `§3.1` / `§3.4` / `§10` 这些编号**，而这些编号在两套体系下指向不同内容。以 EL 为例：

- T-EL-02 → `§2.1`：前半段是「实现模型」，后半段 `## 2. 系统架构` 下没有 2.1
- T-EL-03/04/06 → `§3.1`：前半段是「Run 服务」，后半段 `## 3. 详细设计` 下 `### 3.1` 也是「Run 服务」——**这个恰好对上了**
- T-EL-13/14/15/16/17/18/19/20 → `§3.4`（导出服务）
- T-EL-01 → `§一`（需求与存量功能关系分析）

LV 更明显：`§2.1` 同时指「实现模型」和「架构图」，`§2.2` 同时指「接口设计」和「模块划分」。**T-LV-02 引用 `§2.1`、T-LV-03 引用 `§2.2`，指向哪个全靠读者猜。**

**所以「不影响实现」这话要打个折扣**——它不影响**代码逻辑**，但影响**查文档**。派活时子 agent 按 `§2.2` 找接口设计，如果它按后半段的编号理解，会找到「模块划分」而不是接口表。

**修法建议（比撰写方说的更省事）**：不用重排全文，只需**在每个 design.md 的两套编号之间加一行锚点说明**，例如在「## 一、」之前加：

> > 本文件采用两套编号：§一、§二 为增量设计（含存量分析），§1~§10 为结构化设计章节。`tasks.md` 中引用的 `§2.1`/`§2.2`/`§3.x` 均指**前半段**的增量设计小节。

一句话就能消除歧义，不必动全文引用。**或者**按原计划合并，但注意合并时 `tasks.md` 的引用也要同步。

### 2.5 P2：其他非阻塞项

| 项 | 位置 | 说明 |
|---|---|---|
| `-32602` 未进 §3.2 | `SPECS_INDEX.md:86` IF-01c 用了 `-32602 invalid_params` | §3.2 表里**未收录**。这是 JSON-RPC 标准码（Invalid params），建议补一行：`-32602 | invalid_params | 400 | 参数非法 | LV` |
| `invalid_expr` 未进 §3.2 | `:99` IF-04b 用了 `invalid_expr` | §3.2 缺这一行。建议补：`- | invalid_expr | 400 | 量纲表达式非法 | RS` |
| `not_ready` 未进 §3.2 | `CB tasks.md:75`「安装后 `kernel.create` 以外的方法返回 `not_ready`」 | 该码未在 §3.2 出现。建议补一行 |
| `dependency_missing` / `insufficient_sample` / `native_missing` | CB `spec.md:237/307/391` | 这三个 CB 侧错误码未进 §3.2 |
| 4 份 tasks 修订记录未登记本轮 | LV/EL/RS/CB 的 `tasks.md` 末尾 | 仍停在「第二轮独立评审」。本轮改动未留痕。主工程 §8 已到 v1.8，子系统未同步 |
| 4 份 design 变更历史仍只有 v1.0 | 各 `design.md` §10.2 | 累积 4 轮未记 |
| `EL spec.md:387` 序号重复 | 该行 | `runFingerprint` 编为「2.」，后面 `projectId` 又是「2.」——列表序号错乱（`1,2,2,3,4...`） |
| `SPECS_INDEX.md:153` 措辞过时 | §4 DAG | 「`experiment-ledger` 需两者契约**草案**齐备后开工」——18 条已全部「生效」，此处应改为「冻结」 |

---

## 3. 与撰写方回复的逐条核对

| 撰写方声明 | 复核结论 |
|---|---|
| ① 冻结包方法名与字段已对齐子系统 design | ✅ **属实**。`verifier.descriptor` / `kernel.create+exec` + `requirementsRef` / IF-04a 数组，全部对上。旧名 `compute.session.create`、`lean.verify`、`envLockRef`+`ttlSec` 全部清除。 |
| ② §3 接口表 18 条状态改为「已冻结（2026-12-03）/生效」 | ✅ **属实**，`:57-74` 全部已改，`:76` 补充说明。 |
| ③ 新增 §3.2 错误码映射表，覆盖 LV/CB/EL/RS | ✅ **属实**，28 行，5 列。**但漏了 6 个码**（`-32602`、`invalid_expr`、`not_ready`、`dependency_missing`、`insufficient_sample`、`native_missing`），见 §2.5。 |
| ④ 18 条 IF 样例已补齐 | ✅ **属实**，§3.1 全量 18 行，每行含请求/响应/错误码。**但样例字段名与子系统 spec §6 有 4 处不一致**，见 §2.2/§2.3。 |
| ⑤ `snapshotHash` 全部改为 `runFingerprint`，canonical 规则已固定 | ✅ **属实**。EL `spec.md:387` 已固定「键升序、UTF-8、无多余空白」。 |
| ⑥ EL 的 PDF/LaTeX 任务改为 `python-l3`，并补执行角色映射 | ⚠️ **部分属实**。T-EL-17/18 确实改了，也补了 `:44` 映射表；但**其余 23 条角色列未动**，CB/LV/RS 三个子系统**完全没动**。 |
| ⑦ RS 错误码与 §3.2 对齐 | ✅ **属实**。`invalid_doi` / `upstream_unavailable` / `offline_cache_expired` / `rubric_mismatch` 均在 §3.2。 |
| ⑧ 4 份 spec 人工确认已登记，`status` 改为 `design` | ✅ **属实**。`:42-45`、`:49`、`:204`、§8 v1.8 四处同步。 |
| ⑨ 4 份 design 双套编号尚未合并，列为 code 前收尾 | ✅ **属实**，`:205` 已登记。**但"不影响接口与实现"只对了一半**——不影响代码逻辑，但 `tasks.md` 的 §引用会指错，见 §2.4。 |
| ⑩ 「当前评审分数对应的接口对齐问题已全部消除」 | ⚠️ **大部分属实**。方法名/状态列/错误码体系三件已消除；但**字段名层面的对齐还没做完**（4 处 P1）。 |
| ⑪ 「下一步是 design 闸口确权，然后即可进入 code」 | ✅ **属实且认同**。design 闸口是流程性确认，design 文档本身质量已达标。 |

---

## 4. 门禁清单

### 4.1 建议开工前做（约 1 小时）

| 序号 | 动作 | 谁做 | 预估 |
|---|---|---|---|
| 1 | §3.1 四处字段名与子系统 spec §6 对齐（IF-01b 补 `runId`+`params`、IF-03b/03c 对齐 `ReplayReport`/`DiffReport`、IF-04a 补 `offline`） | 撰写方 | 20 min |
| 2 | §3.2 补 6 个漏掉的错误码 | 撰写方 | 5 min |
| 3 | `DataProfile` / `EnvLock` 字段名统一（`columns` vs `dtypes`+`missing`、`hash` → `envFingerprint`） | 撰写方 | 10 min |
| 4 | design 加一行编号锚点说明（或合并编号 + 同步 tasks 引用） | 撰写方 | 10 min |
| 5 | 4 份 tasks 角色列逐行落映射 | 撰写方 | 30 min |
| 6 | 4 份 tasks 修订记录补本轮 + 4 份 design 变更历史 | 撰写方 | 10 min |
| 7 | `EL spec.md:387` 序号重复修正；`SPECS_INDEX.md:153`「草案」改「冻结」 | 撰写方 | 5 min |

### 4.2 可以并行做（不阻塞开工）

- 首批外部技能 G1~G6 治理（人工安全复核，`research-skills` 侧）
- Lean 工具链离线包体积评估与演示机预装
- 演示数据集快照制作（CB `design.md:138`）
- 决赛材料更新（BP 改「已交付 + 现场可证明」）

### 4.3 明确不做

- 科学计算原生内核 `science_native`：P2 暂缓，`SPECS_INDEX.md:22` 已定，一行适配代码都别写
- 其余 14 条 IF 样例：**已完成 18/18**，无遗留

---

## 5. 评审打分

| 维度 | 第一轮 | 第二轮 | 第三轮 | 第四轮 | 满分 |
|---|---|---|---|---|---|
| SDD 契约合规 | 60 | 100 | 100 | 100 | 100 |
| 事实准确性 | 55 | 88 | 94 | 96 | 100 |
| 内部一致性 | 50 | 82 | 86 | 91 | 100 |
| 赛事目标对齐 | 90 | 95 | 95 | 96 | 100 |
| 工程可落地 | 70 | 85 | 88 | 91 | 100 |
| 复用论证 | 85 | 92 | 94 | 94 | 100 |
| 测试可验收 | 70 | 86 | 90 | 92 | 100 |
| 材料可展示性 | 65 | 80 | 82 | 84 | 100 |
| **综合** | **68** | **88** | **92** | **95** | 100 |

四轮 68 → 88 → 92 → 95。**接口对齐问题已基本清零，剩下的 5 分是文档卫生（编号、角色列、修订记录），不影响工程实质。**

**最终判断：文档侧已经没有任何阻塞编码的问题。** 做不做 §4.1 那 7 件小事都能开写，但做了会更顺。

---

## 6. 接下来真正的工作重心

文档已经写到头了。**从现在起，时间应该花在代码和演示上，不是继续改文档。**

按决赛时间倒排，建议的优先级：

| 优先级 | 事项 | 理由 |
|---|---|---|
| **P0** | T-LV-01（L3 工具透传核实） | 唯一一个可能推翻架构假设的任务，**结论出来前不要写 T-LV-11** |
| **P0** | CB 的 `kernel.create/exec` + `data.inspect` | AC5 的基础，且它是 EL 的上游 |
| **P0** | EL 的 Run 创建 + 快照 + 复跑 | AC1 的基础，证据链的骨架 |
| **P0** | LV 的 `verifier.verify` + 产物落库 | AC3/AC4，BP 承诺的核心 |
| **P1** | RS 的评分卡 + 演示沙盘 | AC2/AC8，现场演示的脚本本体 |
| **P1** | EL 的导出（PDF/LaTeX）+ GenUI 卡片 | AC6 |
| **P1** | 演示数据集 + Lean 离线包 | 现场演示的前置条件，**必须赛前完成** |
| **P2** | 外部技能治理、评分卡细则、模拟评审 | 加分项 |
| **P3** | `science_native` 原生内核 | 已决定暂缓 |

**一条提醒**：写代码时严格按 §3.1 冻结包的接口签名来，因为那是跨子系统的契约；**但字段定义以各子系统 `spec.md §6` 为准**（那里约束更完整）。§4.1 第 1、3 项做完之后，这两者就一致了。
