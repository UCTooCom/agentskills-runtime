# 科研技能包与可信校验文档 Review（第四轮复核）

> 评审对象：`spec.md` / `design.md` / `tasks.md` 最新版
> 复核时间：2026-12-03 00:25（GMT+8）
> 评审性质：独立复核记录，不替代阶段文档，不改变 SDD 阶段状态
> 关联主工程：`../TEC-AGI-AI4S/SPECS_INDEX.md`、`../TEC-AGI-AI4S/review.md`

---

## 0. 结论

**本子系统文档已达标，可以进入编码阶段。**

第三轮遗留两项（章节编号、角色列）**都还没做完**。角色列 27 条**全部仍是 `主控`**，但 `tasks.md:50` 的映射表写得很完整——**只是没落进表格**。

**本轮新发现 1 处字段名偏差**（IF-04a 的 `CitationVerdict`），在主工程侧修。

另有一条**非技术阻塞**需要提醒：首批外部技能治理（G1~G6）**只能由人做**。

---

## 1. 第三轮问题闭环

| 编号 | 第三轮问题 | 本轮结果 | 证据 |
|---|---|---|---|
| P0-1 | 冻结包 IF-04a 单条 vs 批量、三态未体现 | **已闭环** | 主工程 `:98` IF-04a 请求 `[{"doi":...,"expected":{...}}]` 数组、响应 `[{"doi":...,"verdict":"verified","fields":{"title":"match","authors":"match","year":"match","journal":"match"},"source":"crossref","checkedAt":"..."}]` 数组。**批量形态已对齐** `design.md:82`；三态通过 `fields` 逐字段给出 match 状态来表达。 |
| P0-2 | 错误码映射缺失 | **已闭环**（主工程侧） | 主工程 `:133-137` 收录 RS 全部 5 个字符串码 `invalid_doi` / `upstream_unavailable` / `offline_cache_expired` / `rubric_mismatch` / `artifact_missing`，含 HTTP 映射。 |
| P1-1 | 评测集数量不一致 | **已闭环** | `design.md:124`「首批 ≥12 个样本」；`tasks.md:37/118` 一致。 |
| P1-2 | T-RS-23~27 未入依赖图 | **已闭环** | `tasks.md:66` 治理线已在 DAG。 |
| P1-3 | 缺执行角色映射 | **已闭环** | `tasks.md:50` 完整映射表。 |
| P1-4 | 首批外部技能清单缺失 | **已闭环** | `design.md:126-134` 五个候选 + 来源 + 用途 + 治理状态「待 G1~G6」。 |
| P1-5 | 章节编号二义 | **未闭环**（已登记为 code 前收尾） | `design.md` 仍是 `:10` 「一、」+ `:58` 「二、」+ `:138` 「1. 设计概述」… `:221` 「10. 附录」双套。主工程 `:205` 已登记。 |
| P1-6 | 角色列未落进表格 | **未闭环** | 27 条任务角色列**全部仍是 `主控`**；映射表在 `:50` 但表格未落。 |
| P2-1 | `design.md` 变更历史只有 v1.0 | **未闭环** | 累积 4 轮未记。 |

**SDD 契约**：重跑校验，`spec` / `design` / `task` 三份全部 `missing=[] placeholders=[]`（chars 12782 / 7133 / 6269）。

**闸口**：主工程 `:45` 已确认 `research/spec 已 confirm（2026-12-03）；design 待确权`，`status=design`。

---

## 2. 本轮新发现的问题

### 2.1 P1：`CitationVerdict` 字段名不一致（主工程侧修）

主工程 `:98` IF-04a 冻结响应：

```json
[{"doi":"10.xxxx/xxxxx","verdict":"verified","fields":{"title":"match","authors":"match","year":"match","journal":"match"},"source":"crossref","checkedAt":"2026-12-03T10:00:00Z"}]
```

本子系统 `spec.md:512-518`：

| # | spec 字段 | 冻结包字段 | 状态 |
|---|---|---|---|
| 1 | `refId`（指向被核验条目） | `doi` | ⚠️ 语义接近但字段名不同 |
| 2 | **`status`**（取值 `verified`/`unverified`/`mismatch`） | **`verdict`** | ❌ 名字不同（**枚举值相同**） |
| 3 | `checkedFields`（至少含 `title`、`firstAuthor`、`year`） | `fields`（`title`/`authors`/`year`/`journal`） | ⚠️ 名字不同 + **`firstAuthor` vs `authors`** |
| 4 | `mismatchDetail`（status=mismatch 时必填，逐字段给现值与期望值） | 无 | ❌ **缺失** |
| 5 | **`offline`**（必填布尔；为真时必须给缓存时间） | 无 | ❌ **缺失** |
| 6 | 无 | `source` / `checkedAt` | ⚠️ 冻结包多了两个，spec 无定义 |

**两处缺失最要紧**：

1. **`mismatchDetail` 缺失**。`spec.md:517` 明确「当 `status=mismatch` 时必填，逐字段给出现值与期望值」。`design.md:103` 的验收是「`m/s + kg` 判为不一致」——**没有 `mismatchDetail`，用户只知道"不一致"，不知道哪里不一致**，这个校验就没了实用价值。

2. **`offline` 缺失**。`spec.md:518`「必填布尔值；为真时必须给出缓存时间」。**这是离线降级的唯一指示器**——断网演示时（AC8），报告上要能显示"这条引用是离线核验的"。`design.md:136` 的降级文案「Crossref 校验降级为本地缓存」就靠这个字段触发。

**顺带**：`spec.md:516` 的 `checkedFields` 要求含 **`firstAuthor`**（第一作者姓），`design.md:166` 的比对规则也是「第一作者姓一致」，但冻结包写的是 `authors`（作者列表）。**`firstAuthor` 和 `authors` 是不同的判定粒度**——前者比姓，后者比全名列表。冻结包的 `authors:"match"` 暗示比了全名，与设计不符。

**修法**：主工程 `:98` 改为 spec 的字段集：
```json
[{"refId":"cit_1","status":"verified","checkedFields":{"title":"match","firstAuthor":"match","year":"match"},"mismatchDetail":null,"offline":false,"source":"crossref","checkedAt":"2026-12-03T10:00:00Z"}]
```

### 2.2 P1：`UnitVerdict` 与 `ScoreCard` 的字段核对

这两处**基本对得上**，只差一点：

| 模型 | 冻结包 | spec §6 | 状态 |
|---|---|---|---|
| `UnitVerdict`（IF-04b） | `verdict` / `dimension` / `message` | `consistent`（布尔）/ `expectedDimension` / `actualDimension` / `conversionFactor` / `significantDigits` | ⚠️ **结构不同**：`verdict`（字符串）vs `consistent`（布尔）；冻结包**缺 `actualDimension` / `conversionFactor` / `significantDigits`** |
| `ScoreCard`（IF-04c） | `runId` / `total` / `dimensions[{name,weight,score,evidence}]` / `degraded` / `rubricVersion` | `runId` / `rubricVersion` / `dimensions[{score,evidence}]` / `total` / `degraded` | ✅ **对得上**（冻结包多给了 `name` 和 `weight`，`design.md:176` 有六维权重，spec 里 `dimensions` 未明确含 weight） |

**`UnitVerdict` 的问题**：`spec.md:531` 的 `consistent` 是布尔，而冻结包写 `verdict:"consistent"` 是字符串。**布尔和字符串同名不同型**，实现时容易搞混。

另外 `spec.md:532-535` 的 `actualDimension`（实际量纲）、`conversionFactor`（换算系数与来源）、`significantDigits`（有效数字）**在冻结包里都没有**——而 `tasks.md:104` 的验收是「3 位输入不输出 6 位」，**`significantDigits` 就是这个判据的载体**。

**修法**：主工程 `:99` 改用 spec 的字段名与类型。

### 2.3 P1：角色列 27 条全未落（`tasks.md:50` 有映射表但没进表格）

`tasks.md:50` 的映射表写得很完整：

> T-RS-02/12/13 与 SKILL.md/模板类 → `skill-author`；T-RS-03/04/06/08/09/10/11/14/15/24/25/26 → `python-l3`；T-RS-17 的卡片部分 → `web-coder`；T-RS-18 权限 SQL → `主控`；T-RS-20/21/22 → `tester`；T-RS-01/05/07/16/23/27 → `主控`（编排与把关）。

但表格（`:22-48`）的「负责子 agent」列**27 条全是 `主控`**。

**这是四个子系统里最容易修的一个**——映射表已经写好了，往表格里抄一遍就行，零判断。

顺带一提：`tasks.md:50` 把 T-RS-16（评测集）归 `主控`。评测集是数据文件（`evals/*.json`），按 `skill-author` 更合适——不过这属于可商榷，不阻塞。

### 2.4 P1：章节编号二义

同 LV / CB。RS 的 `tasks.md` 引用了 `§1.5`（T-RS-23）、`§2.7`（T-RS-24）、`§3.5`（T-RS-26）、`§3.1`~`§3.4`、`§10`。

**加一行锚点说明即可**。

### 2.5 P2：`invalid_expr` 未进 §3.2

主工程 `:99` IF-04b 的错误码列了 `invalid_expr`，但 §3.2 表里**没有这一行**。

**修法**：主工程 §3.2 补一行 `- | invalid_expr | 400 | 量纲表达式非法 | RS`。

### 2.6 P2：`design.md` 变更历史只有 v1.0

`design.md:227` §10.2 仍是 v1.0（2026-12-01），累积 4 轮未记。`tasks.md:169` 修订记录已到第 3 轮 ✓。

---

## 3. 做得好、应保留的地方

1. **§3.5 插件侧白名单方案**（`design.md:188`）——这是本工程最漂亮的一处设计。

   第三轮的问题是「要么改宿主加 `governanceStatus` 字段（违背零改动红线），要么不校验（违背可信度目标）」。这版的解法是：**把白名单放在插件侧**——`research-skills` 插件自己读 `registry.json`，只有 `passed` 的技能才被它暴露为 Tool，宿主 `SkillToToolAdapter` 完全不感知。

   **这个解法的价值在于：它用"谁负责暴露，谁就负责过滤"的原则化解了矛盾**，而不是靠加字段绕过。评审时这一点讲清楚是加分项。

2. **§2.7 六步治理流水线**（`design.md:117`）——`license_check.py → security_scan.py → dependency_audit.py → adapt.py → vendor.py → eval.py`，**每步产出 JSON 证据并汇总到 `registry.json`**。

   **「每步产出证据」是关键设计**——不是口头流程，是可核查的产物链。且步骤命名与主工程 `research-skill-ecosystem.md` 的六步完全对应，前后自洽。

3. **§2.7 治理禁止项**（`design.md:120`）——「不从未核验镜像仓装载；不把上游宣传当评测；**治理脚本本身不联网**」。最后半句很专业：治理工具自己如果联网，就成了供应链的入口。

4. **§2.8 引用核验降级**（`design.md:136`）——「本地缓存 `references/crossref-cache.jsonl`；**命中率下限 80%**；未命中标 `unverified_cached`；报告固定文案『Crossref 校验降级为本地缓存』」。

   **给出了具体的命中率下限，而不是"尽量用缓存"**。断网演示时有 80% 这个数字兜底，评委能理解系统不是"完全瞎了"。

5. **§3.1 引用核验判据可量化**（`design.md:166`）——「标题相似度 ≥0.92 且第一作者姓一致且年份一致 → `verified`」。**三条件 AND，不是模糊判断**。这是"可核对"的实现基础。

6. **§3.3 六维权重明确**（`design.md:176`）——「可复现 25、证据完整 20、统计严谨 20、引用可信 15、表达清晰 10、结论克制 10」，**合计恰好 100**。这种"权重能加起来"的细节，说明设计者真的算过。

7. **§3.3 降级上限 60 + 未知版本拒算**（`design.md:177-178`）——「降级 Run 总分上限 60」「未知 rubric 版本拒绝计算，避免混算」。**后者是防"不同版本分数混在一起"**，这是评测系统的经典坑。

8. **§1.5 平台内置不算复用率**（`design.md:54` + `spec.md` §5.9）——「WorkBuddy 的 ScienceOra/BioNexus、万方/维普/知网平台应用 → 只作对标与连接器对接，**不计入复用率**」。

   **主动放弃"看起来能算进复用率"的东西，这是诚实度的信号。** 虚标复用率是评审最容易戳穿的地方，文档里明确写清边界，反而可信。

9. **§1.5 上游未做任务级评估**（`design.md:56`）——「上游科研技能库自述『未做任务级评估』，不能直接作为能力证明」。**对外部生态保持判断力**，这是评审很想看到的成熟度。

10. **§2.1 确定性下沉到脚本**（`design.md:75`）——「需要确定性计算的逻辑放 `scripts/`，由技能的 `cli_execute` 调用，**避免让模型口算**」。这是本子系统的设计灵魂。

---

## 4. 门禁判定

| 项 | 状态 |
|---|---|
| 事实准确性 | ✅ 通过 |
| SDD 契约 | ✅ 通过 |
| 主工程接口对齐 | ✅ 方法名/状态/错误码体系对齐；**字段名两处偏差（§2.1 / §2.2）** |
| 内部一致性 | ⚠️ 章节编号二义 |
| 调度依据准确性 | ⚠️ 角色列 27 条全未落（§2.3，但映射表已有，照抄即可） |
| 闸口 | ✅ spec 已人工 confirm，design 待确权（流程性） |
| **外部依赖** | ⚠️ **首批 5 个外部技能待 G1~G6 人工安全复核** |

**本子系统判定：可以进入编码阶段。** 建议先落 §2.3 的角色列（照抄现成映射表，10 分钟）和 §2.1/§2.2 的字段名（主工程侧，10 分钟）。

**关于外部技能的一条重要提醒**：`design.md:130-134` 的五个候选技能治理状态全是「待 G1~G6」，**这一步只能由人做**（`spec.md` §5.9 的明确要求）。

但**不必等它**。主工程 `:180` 的 AC10 判据是「首批 **≤5 个**外部技能均有 `SkillProvenance` 与六步证据」——**≤ 意味着可以更少，甚至可以是 0**。而 `design.md:53` 的自研清单（引用三态核验、单位与数值一致性、AI4S-Bench 评分卡、演示沙盘）才是 AC2/AC8 的必需项。

**建议：先只上线自研四件套，把外部技能复用放到 P1。** 评审现场没有外部技能不影响任何一个 AC，缺了只是少一个加分点；卡着不做则四个 AC 全部延期。

---

## 5. 编码阶段的提醒

1. **先做自研四件套，别等外部技能**（见上）。

2. **确定性逻辑要下沉到脚本**。`design.md:75`「需要确定性计算的逻辑放 `scripts/`，由技能的 `cli_execute` 调用，避免让模型口算」。**评分卡、单位换算、样本量计算绝不能让 LLM 现场生成**。

3. **评分卡必须是纯函数**。`design.md:177`「每维规则为纯函数：输入 Run JSON，输出分数与依据」。`tasks.md:119` 验收「同一 Run 两次评分相同」。**别在计分里掺时间戳、随机数、模型输出**——掺了就不可复算，AC1/AC2 的"可复现"直接崩。

4. **相似度阈值 0.92 要能调**。`design.md:166` 写死了 0.92。**标题写法差异大时 0.92 可能偏严**，评测集里要覆盖边界样本（`tasks.md:118`「≥12 条评测用例覆盖边界」）。

5. **`unverified` 不是 `mismatch`**。查无记录（`unverified`）和元数据不符（`mismatch`）是两种结论，前者是"查不到"，后者是"查到了但对不上"。**混为一谈会导致报告误伤正常文献**。

6. **缓存过期后仍可用但标 `stale=true`**（`design.md:167`）。断网演示时，缓存过期的引用不要直接丢弃，**标出来比丢掉更有用**。

7. **治理脚本要能离线跑**（`design.md:120`「治理脚本本身不联网」）。断网环境里做安全扫描需要本地规则库，**别设计成必须连上游 API 才能扫**。

8. **`registry.json` 要有版本号**。`design.md:118` 记录来源仓库、commit、许可、扫描结论、依赖锁、治理状态——**再加一个 registry 版本号**，否则升级了治理规则无法区分新旧结论。

9. **`mismatchDetail` 和 `offline` 一定要落到位**（§2.1）。`mismatchDetail` 让人知道"哪里不一致"，`offline` 让人知道"这条是不是离线验的"。**两个都是必填**，不是可选元数据。

---

## 6. 本子系统的独特风险

本子系统与其他三个不同：**它的核心风险不在代码，在供应链。**

| 风险 | 已有防护 | 剩余缺口 |
|---|---|---|
| 提示注入 / 恶意脚本 | 六步治理、默认全拒、L3 隔离 | 首批技能尚未实际过 G1~G6 |
| 上游能力虚标 | 只采信自有 AI4S-Bench | 评测集尚未建（≥12 条） |
| 许可不清 | `license_check.py` | 候选来源已定，但未逐个核对 |
| 断网不可用 | 本地缓存 + 80% 命中率下限 | 缓存需赛前预置 |

**这四项都是"人要做"的事，不是代码能自动做完的。** 建议在文档收口之后，紧接一次**外部技能人工安全复核**，把这条链路彻底关掉。但**不要让它挡住自研四件套的编码**。
