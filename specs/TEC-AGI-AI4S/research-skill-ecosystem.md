# 调研补充：多语言技能插件架构与 AgentSkills 科研技能生态复用

> 阶段：research（主工程增补）
> 主工程：`specs/TEC-AGI-AI4S/`
> 关联子系统：`specs/TEC-AGI-AI4S--research-skills/`、`--compute-bridge/`、`--lean-verification/`、`--experiment-ledger/`
> 日期：2026-12-02 · 版本 v1.1 · 状态：已 confirm（2026-12-02）
> 触发：用户补充两点——① 仓颉创新赛资料已写明 ASR 技能插件系统混合使用仓颉（静态）与 Python/TypeScript（动态）并发挥各自优势；② AgentSkills 是开放标准，应先调研已有技能市场与 GitHub 开源科研技能，优先复用，仅对高性能、强安全、私域独立部署的部分用仓颉补充升级。

---

## 1. 调研问题

1. ASR 的「仓颉 + Python + TypeScript」混合语言技能架构是否是既成事实、边界应如何定义？
2. AgentSkills 开放标准下，已有多少可复用的科研技能？质量、许可、安全、适配成本如何？
3. 哪些能力应「直接复用/适配复用」，哪些必须「用仓颉重写或加固」？如何避免重造轮子又不把不可信技能引入决赛演示？

## 2. 结论摘要

1. **混合语言是既有事实，不是新设计**：本地 `skills/` 共 54 个技能目录，脚本文件统计为 `.cj` 196、`.py` 256、`.ts` 98、`.js` 277、`.mjs` 4。架构上应把它固化为「**仓颉做骨架与边界，动态语言做生态与呈现**」的分工规则，而不是全部改写成仓颉。
2. **科研技能生态已相当成熟**：K-Dense-AI 的 `scientific-agent-skills` 提供 163 个科研流程技能（16 个领域，MIT），覆盖基因组、化学信息、医学影像、研究设计、科学传播；另有实证研究技能索引（119 个仓库、23,000+ 技能）与多个技能市场。**优先复用成立**。
3. **但不能直接上线**：该库作者自述「未做任务级评估、未报告宿主选择率」；安全研究显示技能供应链存在系统性风险（ToxicSkills 研究称 36% 技能含提示注入、1467 个恶意载荷；SKILL-INJECT 基准含 202 组注入任务）。必须经过「许可审查 → 安全扫描 → 依赖审计 → 适配 → 私有固化 → 自有评测」六步。
4. **仓颉的定位应是「加固层」而非「重写层」**：只对高性能数值、强安全边界、私域独立部署、确定性复算、证据链与形式化验证用仓颉实现；数据格式生态、科学包、文档渲染继续复用 Python/TS。
5. **对现有方案的影响**：`research-skills` 子系统的 8 个技能不再默认「全部自研」，改为「**3~5 个高价值技能先复用适配，其余自研**」；`compute-bridge` 继续「Python 生态 + 仓颉原生内核（`science_native`）」双轨。现有契约不变，POC 后按 SDD 修订。
6. **国内生态同样可复用，但形态不同**：WorkBuddy（腾讯，SkillHub + AI4S 合作生态）、Trae（`SKILL.md` + 技能市场）、DeepSeek Harness（一切皆插件，14,000+ 插件）、扣子（技能商店 + 插件市场 + MCP）均已形成规模。其共同点是**兼容或接近 `SKILL.md`/插件标准**，但 AI4S 专业能力多以「平台内置应用/连接器」形态存在，不能当作开源技能包直接搬运；可复用的是**技能格式、治理经验与国产权威数据连接器**，需要商务授权与适配，而非「下载即用」。

## 3. AgentSkills 标准现状

| 事实 | 说明 | 来源 |
|---|---|---|
| 标准起源 | Anthropic 于 2025 年 10 月发布 Agent Skills，随后作为开放标准独立运营（`agentskills.io`） | Anthropic 官方公告、arXiv 2608.10906 |
| 治理 | 2026 年捐赠给 Agentic AI Foundation，任何 Agent 可实现 | Anthropic 官方公告 |
| 规模 | 官方称已发布 100 万个技能、安装约 2.8 亿次 | Anthropic 官方公告 |
| 结构 | 目录 + `SKILL.md`（YAML front matter：name/description，正文为指令）+ 可选 `scripts/`、`references/`、`assets/`；按需加载（progressive disclosure） | 官方文档、arXiv 2608.10906 |
| ASR 兼容性 | ASR 的 54 个技能即此结构；`SKILL.md` frontmatter 已含 `name/description/license/version/compatibility`，由 `SkillToToolAdapter` 映射为工具 | 本地核查 |

结论：**格式层面零成本兼容**，外部技能原则上可「拷贝目录即装载」，真实成本在依赖、权限、安全与评测。

## 4. 生态盘点

### 4.1 国际生态

| 名称 | 类型 | 规模/领域 | 许可 | 可复用判断 |
|---|---|---|---|---|
| `anthropics/skills` | 官方示例仓库 | 文档类（docx/xlsx/pptx/pdf）、skill-creator 等 | 官方开源 | **高**：文档处理与技能编写范式可直接借鉴 |
| `K-Dense-AI/scientific-agent-skills` | 科研技能库 | 163 个技能 / 16 领域（基因组、化学信息、医学影像、研究设计、科学传播等）；配套论文 arXiv 2609.00065 | MIT（公开检索） | **高**：科研流程知识可直接复用；但作者明确未做任务级评估 |
| `eturkes/claude-scientific-skills`、`Microck/ordinary-claude-skills` 等聚合仓 | 聚合/镜像 | 100+ 科研技能，含 DeepChem、分子动力学、单细胞等 | 各仓库不一 | **中**：需逐技能核对来源与许可，镜像仓可信度低 |
| `Awesome-Agent-Skills-for-Empirical-Research` | 索引清单 | 119 个仓库、23,000+ 技能，面向经济学/社科/公共卫生等实证研究 | 清单类 | **中**：适合发现，不等于可直接使用 |
| `agentskills.best`、`claudeskil.com`、`hotskills.dev`、`agskills.dev`、`mdskills.ai`、`colaos.ai` | 技能市场/目录 | 按分类检索、安装指引 | 平台条款各异 | **低~中**：用于发现与比对，不作为生产来源 |
| `HKUST-Got-Skills` 资源页 | 学术资源索引 | 面向研究者的推荐技能清单 | 索引类 | **低**：参考价值为主 |

要点：
- 科研技能确实已形成生态，**「文献阅读—研究设计—统计分析—写作—审稿回复」都有现成流程技能**，与我们 `research-skills` 规划的 8 个技能高度重叠。
- 但这些技能的宿主假设是 Claude Code/Cursor 等，工具名、路径、依赖包、网络访问策略与 ASR 不同，**必须适配**，不能「拷进来就宣称可用」。
- K-Dense 论文自述「no task-level evaluation and no host selection rate」，并给出上下文开销（163 个技能的常驻描述占 20 万 token 窗口的 7.1%，中位工作流占 23.9%，29/46 若加载全部参考文件会溢出）。这直接支持我们的「按需加载 + 工具预算」设计，也说明**不能把 163 个技能全量装载**。

### 4.2 国内生态（2026-12-02 补充）

国内智能体平台的技能/插件市场已形成规模，且多数在格式上靠近 `SKILL.md` 标准，具备互操作基础。

| 平台 | 形态 | 技能载体 | 规模/现状 | 开放度 | 可复用判断 |
|---|---|---|---|---|---|
| WorkBuddy（腾讯） | 桌面级 Agent 工作台（Windows/macOS + 云沙箱），2026-03 正式版 | `SKILL.md`；技能市场 SkillHub 分「推荐/SkillHub/套件」，卡片展示使用量与安装量；支持上传本地技能包、从 `.agents` 等目录复制安装且保留原 `SKILL.md` | 开放平台 2026-09 上线，覆盖 55 个专业场景、30+ 垂直领域 | 技能可上传/安装，市场可检索 | **中**：技能包格式与 ASR 接近，可双向搬运，但须过许可与安全审查；AI4S 合作应用不可直接复用 |
| Trae（字节） | IDE / SOLO 智能体 | `SKILL.md` 定义，按需加载（先扫描述、命中再加载正文）；技能市场一键安装 | 技能市场覆盖数据分析、UI 设计、开发工具等 | 市场开放安装，支持自定义智能体 | **中高**：格式同源、按需加载机制与我们一致，适合作互操作验证与技能来源；科研技能占比低 |
| DeepSeek Harness（DSH） | 开源 Agent 运行框架（MIT），2026-08 开发者预览 | 「一切皆插件」，Cordis 插件内核，插件扩展工具/技能/界面；支持「创造模式」对话生成插件 | 第三方插件市场（dshplugins.org 称 14,000+ 插件），已有安全扫描 + 沙盒安装实践 | 开源、插件市场活跃 | **中**：插件多为 TS/JS 形态，需 L3 进程包装；质量参差；其安全治理实践可直接借鉴 |
| 扣子 Coze | 低代码智能体平台 | 技能商店（指令+元数据+可选脚本/模板）+ 插件市场 + MCP；插件可捆绑技能、MCP 与 Panel | 官方与第三方插件规模大，MCP 接入成熟 | 商店开放上架、可分发 | **中**：MCP 工具可直连复用；技能需适配；平台绑定较强 |

#### 4.2.1 WorkBuddy AI4S 合作生态（来自 `workbuddy-AI4S.docx`）

WorkBuddy 联合科研伙伴共建「AI4S 开放生态」，按三类核心能力组织，伙伴能力均以「Buddy 应用」形态上线：

| 类别 | 伙伴/应用 | 能力要点 | 对我们的复用方式 |
|---|---|---|---|
| 科研方法 | 磐石 ScienceOra（中科闻歌） | 16 项专业 Skills + 61 个工具，覆盖文献调研、假设提出、方案设计、建模仿真、验证分析、成果产出六环节 | 不可直接搬运（平台内置应用）；对标其流程编排与技能粒度 |
| 科研方法 | 紫东太初·ScienceLab / 物理所 MatElab | 科学发现/实验/验证三模块；MatElab 以连接器关联实验记录与数据 | 参考其「方法—数据—记录」组织方式 |
| 权威数据 | 万方数据 AI HUB | 1.7 亿条期刊、787 万条学位论文、1700 万条会议论文元数据 | 商务授权后以连接器/MCP 接入，补强文献综述与引用核验 |
| 权威数据 | 维普智图 / 知网基教 | 12.28 亿条文献元数据、8000 万篇中文期刊全文；基教场景文献检索与选题研判 | 同上；中文文献覆盖率是关键增量 |
| 专业工具 | 腾讯健康 BioNexus | 10+ 自研/前沿模型；3 项 Skills + 15 个分析工具；空间转录组 24 分钟完成 3798 spots、3.6 万基因分析 | 不可直接复用；作为 AI4S 场景标杆与对接目标 |
| 专业工具 | 情感机器 PyTRIO / Scinetics 科理新序 | GRPO 强化学习训练 API 与可视化；化合物活性抽取、文档解析、数据库检索 | 作为专业工具对接候选，按场景评估 |

**判断**：
1. **格式红利真实存在**：WorkBuddy 保留原 `SKILL.md`、支持 `.agents` 目录复制安装；Trae 以 `SKILL.md` 定义并按需加载。ASR 可作为技能的「供给方与消费方」双向互操作，这是本土化最直接的收益。
2. **AI4S 专业能力不等于开源技能**：WorkBuddy 的科研伙伴以 Buddy 应用/连接器交付，属商业合作资产，不能当作可下载技能包；把它写进「已复用」会造成能力虚标。
3. **国产权威数据是最高优先级的补强**：万方/维普/知网能显著提升中文文献覆盖与引用可核验率，优先级高于再自研一个通用检索技能，但必须走商务授权与合规评估。
4. **治理经验可直接借用**：DSH 市场的「安全扫描 + 沙盒安装」、WorkBuddy 的「优先官方技能 + 权限/外发提示」，与我们的六步治理同向，可作为产品化参照。

## 5. 可复用性映射（对我们 4 个子系统）

| 我们的能力 | 外部可复用 | 复用方式 | 仍需仓颉/自研的部分 |
|---|---|---|---|
| 文献综述 | 文献检索、阅读报告、引用格式类技能 | 适配检索工具名与输出 schema | 引用三态核验（DOI 四字段比对）与本地缓存 |
| 假设与 DOE | 研究设计（study design）类技能 | 复用流程知识，改写为假设卡六要素 | 样本量门禁与可检验性校验 |
| 统计与结论 | 统计报告、图表规范类技能 | 复用写作规范与检查清单 | 统计量复算、单位一致性、确定性评分 |
| 论文草稿/评审 | 科学写作、审稿回复类技能 | 直接复用模板与 rubric | 与 Run 证据绑定、已核验引用约束 |
| 文档导出 | 官方 docx/xlsx/pptx/pdf 技能 | 直接复用 | 脱敏与降级声明注入 |
| 国内权威文献数据 | 万方 AI HUB / 维普智图 / 知网基教 | 商务授权后以连接器/MCP 接入 | 引用三态核验与本地缓存 |
| 技能互操作 | WorkBuddy / Trae 的 `SKILL.md` 技能包 | 六步治理后搬运或适配 | 安全扫描与自有评测 |
| 计算内核 | Python 科学栈（NumPy/SciPy/pandas） | 复用 | 高性能/确定性部分用仓颉 `science_native`（另见 `research-scientific-lib.md`） |
| 证明与证据链 | 无同类可复用技能 | — | 全自研（Lean 插件、Run 快照、审计包） |

## 6. 多语言分工规则（把既有事实固化为架构约束）

### 6.1 证据

本地 `skills/` 共 54 个技能目录，脚本语言分布：`.cj` 196、`.py` 256、`.ts` 98、`.js` 277、`.mjs` 4。说明 ASR 已经是多语言技能系统，且动态语言承担了大量生态适配工作。

### 6.2 分工矩阵

| 维度 | 仓颉（静态） | Python（动态） | TypeScript/JS（动态） |
|---|---|---|---|
| 性能敏感 | ✅ 数值内核、并发、长驻进程 | ⚠️ 原型/批处理 | ❌ |
| 安全边界 | ✅ 权限、审计、加密、进程隔离、证据链 | ⚠️ 沙箱内脚本 | ⚠️ 前端沙箱 |
| 确定性 | ✅ 编译期类型 + 固定依赖 | ⚠️ 依赖漂移（须 EnvLock） | ⚠️ 依赖漂移 |
| 生态稀缺性 | ❌ 科学包不足 | ✅ pandas/pyarrow/h5py/xarray/scipy | ✅ 文档/前端/Node 工具 |
| 交互与呈现 | ❌ | ⚠️ | ✅ GenUI 卡片、报告渲染 |
| 私域部署 | ✅ 单二进制、离线、信创 | ⚠️ 解释器与包体 | ⚠️ Node 运行时 |

### 6.3 判定规则（新增技能时按序判断）

1. 是否在请求热路径或需要确定性复算？是 → 仓颉。
2. 是否只依赖 Python 独有科学生态（HDF5/NetCDF/Parquet/专业科学包）？是 → Python（L3 进程）。
3. 是否是界面呈现或文档渲染？是 → TypeScript。
4. 是否需要不可信第三方依赖或外网访问？是 → 必须 L3 进程隔离，禁止进宿主进程。
5. 跨语言边界只允许 JSON + 文件 + 标准输入输出，禁止共享内存与动态链接混用。

> 该规则与主工程既有红线一致：技能插件优先、宿主零代码改动；仓颉用于「骨架与边界」，动态语言用于「生态与呈现」。

## 7. 外部技能引入治理（六步，缺一不可）

| 步骤 | 动作 | 通过判据 |
|---|---|---|
| G1 来源与许可 | 记录上游仓库、commit、许可、NOTICE | 许可允许商用与再分发；无许可或不明来源直接拒绝 |
| G2 安全扫描 | 检查提示注入、隐藏指令、`curl \| bash`、base64 混淆、外联域名 | 无高危项；有则拒绝或人工改写 |
| G3 依赖审计 | 列出脚本依赖、网络访问、文件系统范围 | 依赖可离线安装；网络访问在白名单内 |
| G4 适配 | 工具名、路径、权限、输出 schema 对齐 ASR | 在本机可装载并通过冒烟 |
| G5 私有固化 | vendored 到 `skills/`，锁定 commit 与版本，记录来源 | 断网可复现；升级需走评审 |
| G6 自有评测 | 用我们的 AI4S-Bench 跑分，不接受上游「无评估」结论 | 评分卡可重复；引用核验三态正确 |

安全依据：ToxicSkills 研究报告称扫描的技能中 36% 含提示注入、发现 1467 个恶意载荷；SKILL-INJECT 基准用 202 组注入任务证明技能文件是有效攻击面；另有工作对技能供应链做形式化威胁建模（注册表被控、传递依赖投毒等）。因此 G2/G3 不是可选项。

## 8. 决策与对现有方案的影响

### 8.1 决策

1. **采纳「复用优先 + 仓颉加固」策略**：科研流程类技能先复用适配，仓颉只做加固与差异化能力。
2. **`research-skills` 子系统的技能来源改为三分类**：
   - 复用适配（预计 3~5 个）：研究设计、统计报告、科学写作、审稿回复、文档处理；
   - 自研（保留）：引用三态核验、单位一致性、AI4S-Bench 评分卡、演示沙盘；
   - 仓颉加固（新增）：需要确定性复算或私域部署的部分，以 L3 插件/CLI 提供。
3. **不全量装载外部技能**：按需加载，控制常驻描述 token 预算；首批引入不超过 5 个，逐个过六步治理。
4. **不改变现有契约**：`SPECS_INDEX` §3 的 18 条接口保持不变；技能引入属于实现路径调整，不改 IF-04a~d。
5. **国内生态按「格式互操作 + 数据商务接入 + 能力不虚标」三原则处理**：优先接入 WorkBuddy/Trae 的 `SKILL.md` 技能包；万方/维普/知网以商务授权连接器接入；WorkBuddy 的 Buddy 应用、腾讯健康 BioNexus 等平台内置能力只作对标与对接目标，不计入「已复用资产」。

### 8.2 待修订（下一轮 SDD，不在本轮直接改）

- `research-skills/spec.md`：在 §5.1/5.6 增加「技能来源与复用策略」说明；新增需求「外部技能必须经治理六步方可装载」。
- `research-skills/tasks.md`：新增治理任务（许可/安全/依赖/适配/固化/评测），并调整 T-RS-03/12/13 为「先复用后自研」。
- `SPECS_INDEX` §2 `research-skills` 备注与 §7 风险表补充「外部技能供应链风险」。

## 9. 风险登记

| 风险 | 影响 | 缓解 |
|---|---|---|
| 技能供应链攻击（提示注入/恶意脚本） | 数据外泄、越权执行 | 六步治理 + L3 隔离 + 默认全拒权限 + 外联白名单 |
| 上游无评估 | 能力被高估，现场翻车 | 只信自有 AI4S-Bench；上游声明仅作参考 |
| 许可不清/镜像仓污染 | 合规风险 | 只从上游原仓引入并锁 commit；镜像仅用于发现 |
| 上下文预算膨胀 | 工具选择变差、成本上升 | 按需加载；首批 ≤5 个；常驻描述做预算监控 |
| 多语言依赖漂移 | 复跑不一致 | Python 强制 EnvLock；TS 锁 lockfile；仓颉锁版本 |
| 维护分叉 | 上游升级困难 | vendored 目录记录来源与差异补丁，升级走评审 |
| 平台内置能力误判为可复用 | 能力虚标，决赛追问时无法交付 | 明确区分「开源技能包」与「平台合作应用」；只把前者写入复用清单 |
| 国产数据授权与合规 | 文献数据使用受限，成本与周期不确定 | 提前商务接触；先接公开 API/机构授权；演示用公开数据集兜底 |
| 平台格式漂移 | WorkBuddy/Trae 的 `SKILL.md` 约定变化导致互操作失效 | 锁定技能包副本并 vendored；升级走评审 |

## 10. 验收判据（本轮调研落地）

1. 首批引入 ≤5 个外部科研技能，全部通过 G1~G6，且断网可装载。
2. 每个引入技能有来源清单（仓库、commit、许可、NOTICE）与安全扫描记录。
3. 用 AI4S-Bench 对引入技能与自研技能各跑一次，给出可重复评分。
4. 全量技能装载后，常驻工具描述 token 占比有实测数据并低于设定上限。
5. 至少 1 个技能体现「复用适配 + 仓颉加固」组合（如统计报告技能复用写作规范，数值由 `science_native` 复算）。

## 11. 资料来源

1. Anthropic：Agent Skills 捐赠给 Agentic AI Foundation（开放标准、100 万技能/2.8 亿安装）— https://www.anthropic.com/news/donating-agent-skills-to-the-agentic-ai-foundation
2. arXiv 2608.10906《Git Skills: A Dataset of Agent Skills on GitHub》（2025-10 发布、SKILL.md 结构与按需加载）
3. arXiv 2609.00065《Scientific Agent Skills: A Library of Procedural Knowledge for Research Agents》（163 技能/16 领域、上下文开销、无任务级评估）— https://arxiv.org/abs/2609.00065
4. `K-Dense-AI/scientific-agent-skills` — https://github.com/K-Dense-AI/scientific-agent-skills
5. `Awesome-Agent-Skills-for-Empirical-Research`（119 仓库/23,000+ 技能）— https://gitee.com/newarl/Awesome-Agent-Skills-for-Empirical-Research
6. `HKUST-Got-Skills` 资源页 — https://giggleliu.github.io/HKUST-Got-Skills/resources
7. 市场：agentskills.best、claudeskil.com、hotskills.dev、agskills.dev、mdskills.ai、colaos.ai
8. 安全：Snyk《ToxicSkills》（36% 提示注入、1467 恶意载荷）— https://snyk.io/blog/toxicskills-malicious-ai-agent-skills-clawhub/
9. 安全：arXiv 2602.20156《SKILL-INJECT》（202 组注入任务）
10. 安全：arXiv 2603.00195《Formal Analysis and Supply Chain Security for Agentic AI Skills》
11. 本地核查：`skills/` 54 个技能目录与脚本语言分布；`skills/sdd/SKILL.md` frontmatter；`src/skill/skill_to_tool_adapter.cj`
12. WorkBuddy 技能文档（SkillHub/上传/`.agents` 目录/安全提示）— https://www.workbuddy.cn/docs/workbuddy/From-Beginner-to-Expert-Guide/Function-Description/Skills-Market
13. WorkBuddy AI4S 生态文章（本地 `workbuddy-AI4S.docx` 原文）— https://mp.weixin.qq.com/s/9bLVvh5rp2w-sH-hhlJeug ；官网 https://www.workbuddy.cn/
14. Trae 技能文档（`SKILL.md`、按需加载、技能市场）— https://docs.trae.cn/ide_skills
15. DeepSeek Harness 官网（一切皆插件、开源）— https://www.deepseek.com/harness/ ；插件市场 https://dshplugins.org/
16. 扣子 Coze 技能商店 / 插件市场 — https://docs.coze.cn/cozespace_skills_store

## 12. 修订记录

| 日期 | 版本 | 触发来源 | 改动摘要 | 结论 |
|---|---|---|---|---|
| 2026-12-02 | v1.0 | 用户补充多语言架构与技能生态复用方向 | 事实核查、生态盘点、可复用性映射、语言分工矩阵、治理六步、风险与验收判据 | 采纳「复用优先 + 仓颉加固」；首批 ≤5 个技能，现有契约不变 |
| 2026-12-02 | v1.1 | 用户提供 WorkBuddy AI4S 文章并要求补充国内生态 | 新增 §4.2 国内生态盘点（WorkBuddy/Trae/DSH/Coze）与 §4.2.1 WorkBuddy AI4S 合作生态；§5 增补国产数据与技能互操作两行；§8 增补国内三原则；§9 增补三条风险；§11 增补来源 | 国内以「格式互操作 + 数据商务接入 + 能力不虚标」处理；国内平台内置能力不计入已复用资产 |
