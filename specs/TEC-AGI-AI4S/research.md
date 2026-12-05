# 研究文档：TEC-AGI「AI+科学智能」一等奖补齐工程

> 阶段：research
> 主工程：`specs/TEC-AGI-AI4S/`
> 日期：2026-12-02 · 版本 v1.2 · 状态：已 confirm（2026-12-02）
> 上游输入：`cangjieComp/TEC-AGI/` 项目登记表、商业计划书（定稿）、大赛报名操作流程；大赛官网 `https://ccf.org.cn/tecagi2026/brief_2006`；上一轮入驻申请表参考资料（BP v2、工信部揭榜挂帅申报书与答辩 PPT、仓颉生态创新开发挑战赛提交模板）。

---

# 用户原始需求

TEC-AGI 参赛项目「AgentSkills-runtime 采用仓颉编程语言的科研智能体」已入围决赛（AI+科学智能赛道，合肥高新区）。要求：

- 目标：以现有 `apps/agentskills-runtime`（下称 ASR）开源底座为基础，分析**冲击专项赛一等奖并进入全国总决赛前 3 名**还缺哪些功能与特性，并形成可执行的工程补齐方案。
- 范围（In Scope）：ASR 运行时内可落地的软件能力；以 **L3 进程插件/技能/工具形态交付**（此处 L3 指插件隔离轨，与 §5 的 L1/L2/L3 验收档位无关）；必须可演示、可验收、可回放。
- 非范围（Out of Scope）：不重做 BP 与商业叙事（属材料侧）；不做与科学智能无关的通用 Agent 能力扩张；不在本工程内运行 `cjpm build`（编译由人工在独立 cmd 环境执行）。
- 关键约束：仓颉代码必须经 `cangjie-coder` 技能产出；遵循 `docs/uctoo-v4/*` 规范与 `skills/sdd` 六步流程；新增 DDL 入 `sql/incremental/`；新增宿主路由必须登记 `permissions` 与 `role_has_permission`；复用优先（铁律 9）、大工程拆分（铁律 15）。

---

# 研究结果

## 一、现状与定位

### 1.1 参赛定位（来自 BP 定稿）

BP 把本项目定义为「不是对话式助手，而是一条**可复现、可核验、可形式化证明**的科研软件工程流水线」，并向评委承诺三件事：

1. **可复现**：SDD 六步流水线每步中间产物落库、可回放、人在回路设闸口；
2. **可展示**：GenUI 已把公式、曲线、对照表渲染为可交互卡片，并支持动作回传（已实测）；
3. **可验证**：Lean 形式化验证 L3 插件，把关键结论写成 Lean 定理并机器证明（**BP 原文标注"本次参赛拟开发、尚未发布"**）。

前两项已有工程证据，第三项是本项目「一等奖叙事」的承重墙，但当前没有代码。这是本工程的第一优先级缺口。

### 1.2 已交付能力盘点（v0.0.31，代码可查）

| 能力 | 现状 | 证据 |
|---|---|---|
| 工具机制 | `Tool` 接口 + 内置工具注册表 + 分发器 | `src/core/tool/tool.cj:12-57`、`src/tool/builtin_tools_registry.cj:10-28`、`src/tool/tool_dispatcher.cj` |
| 脚本执行 | `python_execute` 单次脚本执行（宿主解释器，超时/输出捕获） | `src/tool/python_executor_tool.cj:20-45`、`:72-79` |
| 插件隔离 | Sync/Dylib 轨已实现；L3 进程轨有 JSON-RPC 客户端与 process 模板 | `src/plugin/plugin_dylib_loader.cj`、`src/app/services/lrt/lrt_plugin_client.cj`、`src/plugin/tools/plugingen/templates/SKILL.process.md.tpl` |
| 技能机制 | `SKILL.md` 技能 → `SkillToToolAdapter` → LLM 可见 Tool | `src/skill/skill_to_tool_adapter.cj:13-80` |
| 权限与审计 | 行级权限开关、执行证据链数据结构 | `src/app/core/PermissionConfig.cj:12-31`、`src/interaction/execution_evidence_recorder.cj:11-60` |
| 持久层 | 任务/产物/消息/SDD 项目 DAO | `src/app/dao/uctoo/AgentTasksDAO.cj`、`LongRunningTaskArtifactDAO.cj`、`AgentMessagesDAO.cj`、`SddProjectsDAO.cj` |
| LRT | 任务提交、事件继电器、SSE | `src/app/tools/long_running_task_tool.cj`、`src/plugin/lrt_event_relay.cj`、`src/mcp/sse_mcp_server.cj` |
| GenUI | 已有独立 SDD 工程与前后端适配 | `specs/genui-chat-integration/`、`src/skill/frontend_tool_adapter.cj` |

### 1.3 差距判定原则

本工程只把「评委在决赛现场能亲眼看到、能当场复跑、能点开证据」的能力算作已补齐。凡属「设计上支持」「规划中」「依赖外部尚未完成」的，一律记为缺口，不做叙事替代。

---

## 二、已有可复用基础设施盘点

| 类别 | 位置 | 可直接复用 | 复用方式 |
|---|---|---|---|
| 工具注册与分发 | `src/core/tool/tool.cj`、`src/tool/tool_dispatcher.cj` | Tool 描述即 LLM 可见 schema，无需另造协议 | 原样调用 |
| 脚本执行 | `src/tool/python_executor_tool.cj` | 一次性执行、超时、stdout/stderr 捕获 | 改造后复用（补会话/依赖/数据资产） |
| L3 进程插件 | `src/app/services/lrt/lrt_plugin_client.cj`、`src/plugin/tools/plugingen/templates/SKILL.process.md.tpl` | JSON-RPC over stdio 的隔离执行与生命周期 | 原样调用 |
| 插件清单 | `src/plugin/plugin_config_parser.cj:25-60` | `plugins.yaml` 解析、依赖排序 | 原样调用 |
| 技能即能力 | `src/skill/skill_to_tool_adapter.cj` | 新能力以技能目录交付，自动进入 Tool 列表 | 原样调用 |
| 执行证据 | `src/interaction/execution_evidence_recorder.cj` | `ExecutionEvidence` 字段可承载实验记录 | 改造后复用（补 Run 维度） |
| 长程任务 | `src/app/tools/long_running_task_tool.cj`、`LongRunningTaskArtifactDAO.cj` | 跨小时任务、检查点、产物落库 | 原样调用 |
| 增量 DDL | `sql/incremental/` | 迁移目录已存在 | 原样沿用 |
| 前端可视化 | `specs/genui-chat-integration/` | 公式/曲线/对照表卡片与动作回传 | 改造后复用（科研模板） |
| 技能生态 | `skills/`（含 `cangjie-coder`、`sdd`、`doc-helper`、`web-search-assistant`、`firecrawl-scraper`、`notebooklm-skill`） | 检索、抓取可复用；`doc-helper` 仅摘要，不承担排版 | 复用（能力限定） |
| 二次开发规范 | `skills/uctoo-dev-manual/`、`docs/uctoo-v4/*` | 接口/表/权限/CRUD 规范 | 原样遵循 |

---

## 三、能力缺口分析（已有 vs 待建）

| 编号 | 缺口 | 现状 | 一等奖要求（本工程目标） | 结论 |
|---|---|---|---|---|
| G1 | Lean 形式化验证 | BP 承诺项，代码库内**无任何 Lean/定理证明实现** | Process 轨插件；定理模板库；证明通过/失败/超时可回放；失败可降级 | 新建（P0） |
| G2 | 科学计算会话与依赖 | 只有一次性 `python_execute`；无内核会话、无依赖锁定、无环境快照、无数据格式读取 | 持久内核、依赖锁定、CSV/Parquet/HDF5/NetCDF 读取、统计与绘图、本地/SLURM 调度 | 改造+新建（P0） |
| G3 | 实验可复现证据链 | 执行证据链记录单次调用，缺「Run」级参数/环境/数据版本/随机种子/commit | Run 实体、一键复跑、差异对比、审计导出 | 改造+新建（P0） |
| G4 | 科研技能包 | 现有技能偏开发/检索，无文献综述、假设与 DOE、统计检验、引用核验、单位一致性、评审模拟 | 8 个科研技能 + 评分卡 | 新建（P0） |
| G5 | 科研成果导出 | 无 PDF/LaTeX 报告导出实现 | 一键导出可交付的研究报告（含图表、证据链、证明状态） | 新建（P1） |
| G6 | 评测与基准 | 有 `eval_runner_tool`，无 AI4S 领域评测集与评分卡 | AI4S-Bench 小样本基准 + 自动评分 | 新建（P1） |
| G7 | 真实科研灯塔案例 | 有金融投研 20 轮迭代；无 AI4S 端到端案例 | 材料/化学/生物任选一的公开数据集端到端案例（问题→数据→实验→证明→报告） | 材料+工程（P1） |
| G8 | 离线与信创适配证据 | 支持离线部署，但缺可核验的离线安装与适配清单 | 纯离线安装脚本、依赖白名单、适配矩阵、审计说明 | 工程+材料（P1） |
| G9 | GenUI 科研模板库 | 已有卡片能力，缺领域模板沉淀 | 公式卡/曲线卡/对照表卡/实验记录卡四类可复用模板 | 改造（P2） |
| G10 | 一键演示沙盘 | 演示靠人工串联 | `ai4s-demo` 一键脚本：三条主线（可复现/可展示/可验证）3 分钟跑通 | 新建（P2） |

---

## 四、推荐工程方案

### 4.1 总体形态

在主工程 `TEC-AGI-AI4S` 下拆 4 个子系统，全部以「技能 / L3 进程插件 / 工具」形态交付，不改写宿主既有调用链，只在既有扩展点增量挂接：

1. `lean-verification`（LV）：Lean 4 形式化验证 L3 进程插件 + 定理模板库。
2. `compute-bridge`（CB）：科学计算与数据互操作桥（内核会话、依赖锁定、数据读取、调度）。
3. `experiment-ledger`（EL）：实验可复现证据链（Run 实体、复跑、差异、导出）。
4. `research-skills`（RS）：科研技能包与可信校验（文献、假设/DOE、统计、引用、单位、评审、评分卡）。

### 4.2 核心编排草图

```
用户科研目标
   │
   ▼
SDD 六步（research → spec → design → tasks → code → test）
   │                                   │
   │                                   ├─► CB：数据读取/统计/绘图（会话+依赖锁）
   │                                   ├─► LV：定理编写与机器证明（L3 进程轨）
   │                                   ▼
   └──────────────────────────► EL：Run 记录（参数/环境/数据/种子/commit）
                                       │
                                       ├─► 一键复跑 → 差异对比
                                       ├─► GenUI 卡片 / PDF / LaTeX 报告
                                       └─► 审计导出（证据链）
                                              ▲
                                              │
                                        RS：文献/统计/引用/单位/评审/评分卡
```

### 4.3 复用决策（铁律 9）

- 默认复用：`Tool` 机制、L3 进程轨、`plugins.yaml`、技能机制、`long_running_task_artifact`、`execution_evidence_recorder`、`sql/incremental`、GenUI 卡片、检索类技能。
- 需新建的仅三处，理由如下：
  1. **Lean 插件本体**：既有插件轨只提供运行容器，不提供 Lean 语义；语义不可复用。
  2. **科研数据资产与依赖锁**：`python_execute` 是「脚本即弃」的一次性执行，既有表无「环境/依赖/数据版本」维度；跨域隔离要求独立记录。
  3. **Run 索引**：`long_running_task_artifact` 以「产物」为中心，无法表达「一次实验 = 参数+环境+数据+代码+种子+结论」的强一致快照；且复跑需稳定主键。优先以既有表加 JSON 承载，仅在检索性能与唯一性不足时新建轻量表（见 EL design §2.3）。

### 4.4 需新建的最小集合

- 4 个技能目录（`skills/lean-verification`、`skills/compute-bridge`、`skills/experiment-ledger`、`skills/research-skills`）；
- 1 个 L3 插件工程（Lean verifier，`--mode process`）；
- 3 张以内增量 DDL（优先 0 张，全部落 JSON 字段）；
- 1 套评测集与评分卡（`skills/research-skills/evals/`）；
- 1 个演示沙盘脚本（`skills/research-skills/scripts/ai4s_demo.*`）。

### 4.5 交付形态红线（技能插件优先，宿主只做公共基础设施）

本工程的新需求与新特性**默认全部以 `skills/` 目录下的技能/插件形态交付**，原因有三：① 技能可独立安装、卸载、回滚，符合「一切皆技能」与现场热插拔要求；② 不必重编宿主即可迭代，规避 `cjpm build` 长编译；③ 能力边界清晰，便于评审与第三方复核。

允许动宿主的唯一情形是「运行时公共基础设施」缺口，且必须同时满足：被 ≥2 个子系统依赖、无法在插件侧实现、改动最小且向后兼容。当前盘点结论：

| 类别 | 是否动宿主 | 说明 |
|---|---|---|
| Lean 语义、定理模板、证明执行 | 否 | 全部在 `skills/lean-verification/` L3 插件内 |
| 科学计算会话、依赖锁、数据画像、绘图、调度 | 否 | 全部在 `skills/compute-bridge/` 插件内 |
| Run 快照、复跑、差异、报告导出 | 否 | 全部在 `skills/experiment-ledger/` 插件内，路由走既有 `external_plugin_route_gateway` |
| 科研技能、引用核验、评分卡、演示沙盘 | 否 | 纯技能目录 + 数据文件 |
| 工具暴露桥接（L3 工具透传给 Agent） | 待核实 | 若既有 `plugin_agent_tools` 不支持 L3 工具透传，则属公共基础设施扩展，须单列并在 SPECS_INDEX §6 登记 |
| 权限可调用性 | 否（数据登记） | 仅新增 `permissions` / `role_has_permission` 数据行 |
| 产物登记 | 否（复用既有字段） | `long_running_task_artifact` 无 `usage` 列；统一用 `artifact_type`（proof/data/report/artifact）+ `verification_result.kind`（如 `ai4s_run`），不新增列 |

**宿主代码改动预算：0 处**（工具桥接若核实不足则为 1 处，且必须先登记）。

### 4.6 科学计算原生内核候选（2026-12-02 增补）

社区仓颉科学计算库 `Cangjie-TPC/scientific`（Apache-2.0，约 3.1 万行，覆盖线性代数/统计检验/FFT/ODE/绘图）已评估完毕，结论：

- **列为 P2 备选（2026-12-02 决定暂缓）**：作为 `compute-bridge` 的可选「仓颉原生数值内核 `science_native`」，承担线性代数、统计检验、FFT、ODE 与无头绘图，增强「采用仓颉编程语言」的技术叙事与结果确定性。**当前不启动 POC、不纳入一等奖基线**，先做 P0/P1。
- **暂不进 `libs/`**：该库为 executable + `bin-dependencies` 形态，依赖 OpenBLAS/LAPACKE/matplot++/gnuplot 等原生库，直接进 `libs/` 会把原生工具链变成所有宿主构建者的强制前置条件，违反公共基础设施最小改动原则；先以独立 CLI/进程接入，宿主零链接改动。
- **不替代 Python**：CSV/Parquet/HDF5/NetCDF 读取、内核会话、依赖锁、调度与产物登记仍由 Python 侧承担。
- **前置门槛**：cjc 1.1.3 重编译、离线 DLL 打包、无头出图验证、信创 ARM 验证、许可 NOTICE、与 numpy/scipy 的 10 组交叉校验。

详细事实、路线比较、风险与 POC 判据见 `specs/TEC-AGI-AI4S/research-scientific-lib.md`。

### 4.7 多语言技能架构与科研技能生态复用（2026-12-02 增补）

仓颉创新赛资料已明确：ASR 技能插件系统混合使用仓颉（静态）与 Python/TypeScript（动态），发挥各自所长。本地核查结果与该表述一致——`skills/` 共 54 个技能目录，脚本文件 `.cj` 196、`.py` 256、`.ts` 98、`.js` 277、`.mjs` 4。据此固化两条策略：

- **语言分工**：仓颉负责骨架与边界（性能敏感、安全边界、确定性、私域部署、证据链、形式化验证）；Python 负责科学生态（pandas/pyarrow/h5py/xarray/scipy）；TypeScript 负责 GenUI 与文档呈现。跨语言边界只走 JSON/文件/标准输入输出，禁止共享内存混链。
- **复用优先 + 仓颉加固**：AgentSkills 已成开放标准（Anthropic 2025-10 发布，后捐赠 Agentic AI Foundation，官方称 100 万技能/2.8 亿安装）。K-Dense-AI `scientific-agent-skills` 已提供 163 个科研流程技能（16 领域，MIT），另有 119 仓库/23,000+ 技能的实证研究索引。因此 `research-skills` 改为「首批 ≤5 个外部技能复用适配 + 关键能力自研 + 高性能/强安全部分用仓颉加固」，不再默认全部自研。

同时必须执行**六步引入治理**（来源与许可 → 安全扫描 → 依赖审计 → 适配 → 私有固化 → 自有评测）：安全研究显示技能供应链风险真实存在（ToxicSkills 报告 36% 技能含提示注入、1467 个恶意载荷；SKILL-INJECT 基准含 202 组注入任务），且上游科研技能库自述「未做任务级评估」。

完整证据、生态盘点、可复用性映射、分工矩阵、治理流程与风险见 `specs/TEC-AGI-AI4S/research-skill-ecosystem.md`。

---

## 五、与一等奖评分维度映射

> 大赛官网仅公布赛道方向、奖项与赛程，未公布逐项分值。下表按决赛路演通行评审维度组织，并与 BP 已承诺内容逐条对齐，确保「说的」与「能演示的」一致。

| 评审维度 | 评委关注点 | 当前证据 | 本工程补齐后证据 | 归属子系统 |
|---|---|---|---|---|
| 技术先进性与创新性 | 是否有代际差、是否原创范式 | 确定性代码生成、三轨隔离、国标实现 | + Lean 机器证明闭环、+ 实验证据链（同业少见的「可证明」） | LV / EL |
| 赛道契合度（AI4S） | 是否真做科学计算与自动化研发 | GenUI 展示、SDD 流水线 | + 真实公开数据集端到端、+ 科学计算会话与调度 | CB / RS |
| 产品成熟度与可演示 | 现场能否 3 分钟跑通 | 手工演示 | + 一键沙盘、+ 报告导出、+ 评分卡 | EL / RS |
| 可复现与可审计 | 结果能否被第三方复核 | SDD 产物落库 | + Run 快照、+ 一键复跑、+ 审计导出 | EL |
| 安全合规与自主可控 | 离线、权限、证据 | RBAC/沙箱/证据链 | + 离线安装清单、+ 证明过程留痕 | LV / 材料 |
| 市场与落地 | 是否有真实场景与订单路径 | 金融投研 20 轮、合肥意向 | + AI4S 灯塔案例与场景对接清单 | 材料 / RS |

---

## 六、决赛材料清单（非代码，但缺一即扣分）

1. 更新版 BP：把「Lean 拟开发」改为「已交付 + 现场可证明」，附仓库 tag 与演示视频链接。
2. 3 分钟 Demo 视频 + 现场沙盘脚本（离线可跑）。
3. 一页「可信证据页」：Run 快照样例、证明通过截图、审计导出样例。
4. 开源仓库 tag（建议 `v0.1.0-ai4s`）与 MIT 许可、双仓地址、Release 说明。
5. 安全与合规材料：离线安装说明、依赖白名单、权限矩阵、日志留存说明。
6. 场景对接清单：合肥高新区 5 个开放场景的匹配说明与意向沟通记录。
7. 团队与知识产权材料：软著/专利申请受理号、赛事荣誉、演讲证明。

---

## 七、关键设计决策与风险

1. **决策：Lean 只做「最小可验证子集」**。首版覆盖 6 类定理模板（数值等价、单位一致、边界约束、守恒、单调性、误差上界），不承诺通用数学库。原因：决赛窗口有限，广度换不来可信度。
2. **决策：科学计算不重造内核**。复用宿主 Python 解释器与 Process 轨，自建「会话 + 锁文件 + 数据资产登记」，避免与 Jupyter 生态正面重写。
3. **决策：Run 记录优先落 JSON**。先以 `long_running_task_artifact` 承载，检索不足再新建轻量表，避免过早建表。
4. **风险：Lean 工具链离线分发体积大** → 提供「预编译二进制 + 校验和 + 离线安装脚本」，演示机预置。
5. **风险：评委质疑「证明的是玩具定理」** → 每个模板必须绑定真实科研产物（如拟合参数、单位换算、误差界），并在报告中展示「定理—数据—结论」三联。
6. **约束：AI 不运行 `cjpm build`**；所有编译与联调由人工在独立 cmd 环境执行并回传。
7. **约束：不修改 `src/app/` 冻结区**，新增能力一律走技能/插件扩展点。

---

## 八、后续步骤指引

- spec：为 4 个子系统各写 6 章需求规格，需求编号 `REQ-LV/CB/EL/RS-NNN`，全部 EARS 化并附验收条件。
- design：先做「需求—存量功能」复用分析（标 `文件:行号`），再给增量设计、接口、数据、可观测、人在回路、防回退。
- tasks：每子系统 ≤ 40 条任务，含跨边界冒烟 3 条主干 + 1 条异常，覆盖矩阵与终验清单。

---

# 附录 A：本研究直接复用的关键文件索引

| 用途 | 文件 | 方式 |
|---|---|---|
| 工具协议 | `src/core/tool/tool.cj` | 原样调用 |
| 工具注册 | `src/tool/builtin_tools_registry.cj` | 改造复用 |
| 脚本执行 | `src/tool/python_executor_tool.cj` | 改造复用 |
| L3 客户端 | `src/app/services/lrt/lrt_plugin_client.cj` | 原样调用 |
| Process 插件模板 | `src/plugin/tools/plugingen/templates/SKILL.process.md.tpl` | 原样调用 |
| 插件清单解析 | `src/plugin/plugin_config_parser.cj` | 原样调用 |
| 技能适配 | `src/skill/skill_to_tool_adapter.cj` | 原样调用 |
| 执行证据 | `src/interaction/execution_evidence_recorder.cj` | 改造复用 |
| 产物 DAO | `src/app/dao/uctoo/LongRunningTaskArtifactDAO.cj` | 改造复用 |
| 增量 DDL | `sql/incremental/` | 原样沿用 |
| GenUI 工程 | `specs/genui-chat-integration/` | 改造复用 |

# 附录 B：资料来源

1. `cangjieComp/TEC-AGI/1-项目登记表-2026.pdf`
2. `cangjieComp/TEC-AGI/2-商业计划书-2026-定稿.docx`
3. `cangjieComp/TEC-AGI/3-2026全国通用人工智能创新应用大赛报名操作流程.pdf`
4. 大赛官网赛道与奖项说明页（2026-12-01 查阅）
5. 入驻申请表参考资料：`OpenCangjie-AgentSkills-runtime-BP-v2.pptx`、`申报书-0821-1.docx`、`工信部揭榜挂帅答辩PPT-智能体互联网体系架构-哈尔滨工程大学.pptx`、`仓颉生态创新开发挑战赛作品提交模板.docx`
6. 仓颉科学计算库 `D:\UCT\products\atomgit\scientific`（`Cangjie-TPC/scientific`，commit `3cd93305`，2025-12-06）及其 README/源码；参考文章 `https://mp.weixin.qq.com/s/xksJTfpRzNpUTw8z6ScjuQ`（反爬返回空，未采用其表述）。评估详见 `research-scientific-lib.md`。
7. AgentSkills 标准与科研技能生态：Anthropic 官方公告、arXiv 2608.10906、arXiv 2609.00065、`K-Dense-AI/scientific-agent-skills`、`Awesome-Agent-Skills-for-Empirical-Research`、Snyk ToxicSkills、arXiv 2602.20156、arXiv 2603.00195；详见 `research-skill-ecosystem.md` §11。
