# 技术设计：科研技能包与可信校验（research-skills）

> 关联需求：`specs/TEC-AGI-AI4S--research-skills/spec.md`
> 关联主工程：`specs/TEC-AGI-AI4S/SPECS_INDEX.md`
> 日期：2026-12-02 · 版本 v1.1 · 状态：草稿
> 约束：仓颉代码经 `cangjie-coder`；技能以 AgentSkills 标准交付；AI 不运行 `cjpm build`。

---

## 一、需求与存量功能关系分析

### 1.1 已实现功能（可直接复用）

| 需求功能 | 存量功能 | 代码位置 | 匹配度 |
|---|---|---|---|
| 技能即工具 | `SkillToToolAdapter` | `src/skill/skill_to_tool_adapter.cj:13-80` | 100% |
| 工具声明 | `Tool` 接口 | `src/core/tool/tool.cj:12-57` | 100% |
| 技能目录规范 | 既有技能样例 | `skills/cangjie-coder/`、`skills/sdd/`、`skills/doc-helper/` | 100% |
| 联网检索 | 检索类技能 | `skills/web-search-assistant/`、`skills/firecrawl-scraper/`、`skills/multi-search-engine/` | 100% |
| 文档摘要与文本预处理 | 文档技能 | `skills/doc-helper/` | 仅摘要，不做 PDF/LaTeX |
| 评测运行 | 评测工具 | `src/tool/eval_runner_tool.cj` | 部分（无 AI4S rubric） |
| 证据读取 | 证据链接口 | SPECS_INDEX IF-03a~e | 部分（待 EL 落地） |

### 1.2 需要扩展的功能

| 需求功能 | 存量功能 | 扩展方向 | 复用度 |
|---|---|---|---|
| 引用核验 | 检索技能只返回条目 | 增加 DOI 元数据比对与三态结论 | 部分 |
| 评分卡 | `eval_runner_tool` | 增加六维 rubric 与确定性计分 | 部分 |
| 草稿模板 | 本技能自有模板资源 | 新增科研论文模板与引用占位；不复用 `doc-helper` 渲染 | 新增 |

### 1.3 需要新增的功能

| 需求功能 | 为什么复用不成立 | 新增范围 |
|---|---|---|
| 假设/DOE 技能 | 代码库无科研设计相关技能 | `skills/hypothesis-doe/` |
| 统计结论技能 | 统计在 CB，措辞与结论校验无实现 | `skills/stats-report/` |
| 单位校核技能 | 无任何量纲处理实现 | `skills/unit-check/` |
| 模拟评审技能 | 无评审 rubric 与流程 | `skills/peer-review-sim/` |
| AI4S-Bench | 无领域评测集与评分规则 | `skills/ai4s-bench/` + `evals/` |

### 1.4 复用结论

技能装载、工具暴露、检索、文档渲染、评测执行五条链路复用，复用率约 55%。新增全部是技能目录与数据文件，零宿主代码改动；仅在权限表登记技能能力。

---

### 1.5 技能来源与复用策略

| 分类 | 技能 | 处理方式 |
|---|---|---|
| 开源可复用（首批 ≤5） | 研究设计、统计报告、科学写作、审稿回复、文档处理 | 从 AgentSkills 生态选型，经六步治理后 vendored |
| 自研 | 引用三态核验、单位与数值一致性、AI4S-Bench 评分卡、演示沙盘 | 保持自研，保证确定性与可复现 |
| 平台内置不可复用 | WorkBuddy 的 ScienceOra/BioNexus、万方/维普/知网平台应用 | 只作对标与连接器对接，不计入复用率 |

复用不成立的部分：外部技能假设 Claude/Cursor 宿主与 Python 包环境，工具名、路径、权限模型与 ASR 不同，必须适配；上游科研技能库自述未做任务级评估，不能直接作为能力证明。

## 二、增量设计方案

### 2.1 实现模型

```
skills/
├─ literature-review/     SKILL.md + scripts/search.py + references/
├─ hypothesis-doe/        SKILL.md + scripts/design.py
├─ stats-report/          SKILL.md + scripts/report.py
├─ citation-check/        SKILL.md + scripts/crossref.py + cache/
├─ unit-check/            SKILL.md + scripts/dim.py
├─ paper-draft/           SKILL.md + templates/
├─ peer-review-sim/       SKILL.md + rubrics/
└─ ai4s-bench/            SKILL.md + rubric.json + evals/*.json + scripts/score.py
```

- 每个技能遵循既有 `SKILL.md` 结构（frontmatter + 使用说明 + 工具契约 + 示例）。
- 需要确定性计算的逻辑放 `scripts/`，由技能的 `cli_execute` 调用，避免让模型口算。
- 评分规则以 `rubric.json` 数据化，规则变更只改数据并升版本。

### 2.2 接口设计

| 接口 | 形态 | 请求 | 响应 |
|---|---|---|---|
| IF-04a `research.citation.verify` | 技能脚本 `citation-check` | `CitationRef[]` | `CitationVerdict[]` |
| IF-04b `research.unit.check` | 技能脚本 `unit-check` | `(expr, expectedDimension)` | `UnitVerdict` |
| IF-04c `research.eval.score` | 技能脚本 `ai4s-bench` | `runId` | `ScoreCard` |
| IF-04d `research.review.simulate` | 技能 `peer-review-sim` | `manuscriptRef` | `ReviewReport` |

- 幂等：核验按 `doi + cacheDate` 缓存 90 天；评分卡按 `runId + rubricVersion` 保证确定性。
- 错误：统一 `{code, message}`，`code` 使用技能内定义的可读字符串：`invalid_doi`、`upstream_unavailable`、`offline_cache_expired`、`no_results`、`invalid_expr`、`run_not_found`、`rubric_mismatch`、`artifact_missing`；与主工程 §3.2 映射表一致。

### 2.3 数据模型

- **不新建表**。评分卡与核验报告随 Run 产物写入（`artifact_type='report'`，`verification_result.kind='ai4s_scorecard'` / `'ai4s_citation_report'`），由 EL 导出。
- 引用缓存为技能目录下 `cache/crossref.jsonl`，按 DOI 去重，记录抓取时间与响应哈希。

### 2.4 进度与可观测

- 日志：`skill`、`action`、`duration_ms`、`result`、`source`（online/cache）。
- 指标：`citation_verified_total`、`citation_mismatch_total`、`scorecard_total`、`skill_error_total`。
- 长任务（综述、草稿）经 LRT 提交，阶段推送。

### 2.5 人在回路

1. 引用 `mismatch` 必须人工确认是录入错误还是元数据差异（闸口一）。
2. 评分卡低分时由课题负责人决定改进方向（闸口二）。
3. 模拟评审结论只能用于自检，对外提交前须人工复核（闸口三）。

### 2.6 防回退约束

- 禁止：虚构 DOI/期刊名；未核验条目伪装成已核验；同一 Run 评分不稳定；离线核验不标注。
- 判据：随机抽 5 条引用在 Crossref 复核；两次评分分数相同；报告中出现「离线核验」标记。

---

### 2.7 外部技能治理流水线

- **目录**：`skills/research-skills/governance/` 存放治理脚本与 `registry.json`；`skills/research-skills/vendor/<skill-id>/` 存放固化副本。
- **六步脚本**：`license_check.py` → `security_scan.py` → `dependency_audit.py` → `adapt.py` → `vendor.py` → `eval.py`，每步产出 JSON 证据并汇总到 `registry.json`。
- **登记**：每个技能写入 `SkillProvenance`（来源仓库、commit、许可、扫描结论、依赖锁、治理状态）；未 `passed` 的技能不由本插件暴露为工具。
- **首批清单**：研究设计、统计报告、科学写作、审稿回复、文档处理；逐个评估，不批量导入。
- **禁止项**：不从未核验镜像仓装载；不把上游宣传当评测；治理脚本本身不联网。

### 2.8 AI4S-Bench 最小评测集与首批外部技能

- **最小评测集**：首批 ≥12 个样本，覆盖引用核验、单位校核、统计结论、证明状态解读；每个样本含输入、金标、允许降级、rubric 打分与证据文件。
- **计分稳定性**：同一 `runId` 重复评分必须完全一致；六维权重合计 100，权重与金标随评测集版本化。
- **首批外部技能（候选，commit 在 G1 锁定时登记）**：

| 技能 | 候选来源 | 用途 | 治理状态 |
|---|---|---|---|
| 研究设计 | K-Dense `scientific-agent-skills` | 假设与 DOE 流程 | 待 G1~G6 |
| 统计报告 | K-Dense `scientific-agent-skills` | 统计结果表述规范 | 待 G1~G6 |
| 科学写作 | K-Dense `scientific-agent-skills` | 论文草稿结构 | 待 G1~G6 |
| 审稿回复 | K-Dense `scientific-agent-skills` | 审稿意见回应 | 待 G1~G6 |
| 文档处理 | `anthropics/skills`（docx/pdf） | 摘要与格式转换 | 待 G1~G6 |

- **引用核验降级**：本地缓存 `references/crossref-cache.jsonl`；命中率下限 80%；未命中标 `unverified_cached`；报告固定文案「Crossref 校验降级为本地缓存」。

- **复用优先级**：外部技能复用为 P1，允许首批为 0；P0 先上线自研四件套（引用三态核验、单位校核、评分卡、演示沙盘），外部技能不阻塞 AC2/AC8。

## 1. 设计概述

### 1.1 设计目标

让每一个科研技能都可独立安装、可被模型调用、可被评测，并让「引用、单位、统计、评分」四类结论可核对。

### 1.2 设计原则

技能小而专、确定性下沉到脚本、可信度显式三态、离线可降级、评测数据化。

### 1.3 技术选型

| 组件 | 技术选型 | 说明 |
|---|---|---|
| 技能载体 | AgentSkills `SKILL.md` | 与既有技能一致 |
| 脚本 | Python | 复用宿主执行能力 |
| 元数据 | Crossref/DataCite REST | 离线走本地缓存 |
| 评分 | JSON rubric | 版本化、可复算 |

## 2. 系统架构

见 §2.1。技能之间不互相调用内部脚本，跨技能一律走公开工具接口。

## 3. 详细设计

### 3.1 引用核验

- 输入归一化：DOI 提取、标题去噪、作者取姓。
- 比对规则：标题相似度 ≥0.92 且第一作者姓一致且年份一致 → `verified`；任一不一致 → `mismatch`；查无记录 → `unverified`。
- 缓存策略：90 天；过期后仍可用但标注 `stale=true`。

### 3.2 单位校核

- 词法分析单位符号 → 量纲向量；四则运算按向量加减；指数按整数缩放。
- 有效数字按输入最小值截断并提示。

### 3.3 评分卡

- 六维权重：可复现 25、证据完整 20、统计严谨 20、引用可信 15、表达清晰 10、结论克制 10。
- 每维规则为纯函数：输入 Run JSON，输出分数与依据；降级 Run 总分上限 60。
- 未知 rubric 版本拒绝计算，避免混算。

### 3.4 演示沙盘

- 单一入口脚本按阶段调用各技能；每阶段产物落 Run；任一步失败保留上一步产物并输出原因。

### 3.5 国产数据接入与技能清单

- **连接器配置**：`skills/research-skills/connectors/{wanfang,vip,cnki}.yaml` 只存端点与字段映射，凭证经 SecretCrypto 注入，不入库明文。
- **优先与降级**：检索与核验按「已授权国产源 → Crossref/公开源 → 本地缓存」顺序选择，报告中标注实际数据源与降级状态。
- **技能清单**：`governance/registry.json` 由 `research-skills` 插件独占读取；只有 `governanceStatus=passed` 的技能才被本插件暴露为 Tool，宿主 `SkillToToolAdapter` 不感知 `SkillProvenance`，保持宿主零改动。AC10 由插件侧 L1/L2 用例证明（未治理技能不可见），不改宿主代码。
- **能力边界**：万方/维普/知网为商业授权数据，未授权时不得默认启用；平台内置应用（ScienceOra/BioNexus）只作对标。

## 4. 数据设计

无新表；`ScoreCard`、`CitationVerdict` 作为 JSON 产物；缓存为本地文件。

## 5. API 设计

不新增宿主路由；能力经技能工具暴露。若管理端需查看评分卡，复用 EL 的 Run 详情接口。

## 6. 接口设计

对外仅 IF-04a~d；对内调用 IF-01c（模板列表）、IF-02a/b（执行与数据画像）、IF-03a/e（Run 读写）。

## 7. 安全设计

技能权限逐项登记（`research:cite`、`research:score` 等）；联网仅限元数据域名白名单；草稿与数据不出域；评审与评分均标注非正式。

## 8. 性能设计

检索并发 4；核验批量 20 条 ≤30 秒；评分 ≤10 秒；沙盘 ≤180 秒。

## 9. 部署设计

技能目录随包分发；缓存目录可写；离线场景预置示例缓存的公开元数据子集。

### 9.1 技能库部署

- 外部技能以 vendored 副本随技能目录分发，记录来源与差异补丁；升级走治理流水线。
- 断网环境只启用 `governanceStatus=passed` 且依赖可离线的技能。
- 国产数据连接器按授权状态启停；未授权时自动回退公开源并标注。

## 10. 附录

### 10.1 参考文档

`skills/sdd/SKILL.md`、`skills/doc-helper/SKILL.md`、主工程 `research.md`。

### 10.2 变更历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| 1.0 | 2026-12-01 | 主工程 | 初始版本 |
