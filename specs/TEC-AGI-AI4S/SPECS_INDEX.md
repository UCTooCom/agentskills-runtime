# 主工程子系统 SDD 工程目录（SPECS_INDEX）

> 主工程：`TEC-AGI-AI4S`（TEC-AGI「AI+科学智能」一等奖补齐工程）
> 维护落点：`specs/TEC-AGI-AI4S/SPECS_INDEX.md` —— 主工程目录内唯一权威账本
> 维护人：主工程闸口决策人（每个子系统闸门确认后**必须**回到本表更新一次）
> 铁律依据：**铁律 15**（大工程拆分：颗粒度、可验收、可组合集成、主工程维护子系统目录）
> 配套：各子系统 `spec.md` / `design.md` / `tasks.md`
> **append-only**：状态不原地覆盖，旧状态按时间记一笔；每次改动在 §8 修订记录留痕。

---

## 1. 工程总览

- **一句话定位**：把 ASR 从「可复现的 AI 开发框架」升级为「**可复现、可展示、可形式化证明**的科研软件工程流水线」，用可现场演示的工程证据补齐 BP 中「Lean 拟开发」的承诺缺口，支撑 TEC-AGI AI+科学智能赛道一等奖与总决赛前 3 名。
- **交付面**（能独立上线/独立开关/独立回滚 = 一个候选子系统）：
  1. Lean 形式化验证 L3 插件（独立插件工程，可单独安装/卸载，不重编宿主）
  2. 科学计算与数据互操作桥（技能 + 进程会话，可按数据源/内核单独启停）
  3. 实验可复现证据链（独立服务 + 独立管理接口，可独立回滚）
  4. 科研技能包与可信校验（逐技能装卸，独立评测集）
- **交付形态红线（复核口径）**：本工程新能力**默认全部以 `skills/` 技能/插件形态交付**；只有「被 ≥2 子系统依赖、插件侧无法实现、改动最小且向后兼容」的运行时公共基础设施缺口才允许进宿主，且必须在 §6 登记。
- **宿主改动预算**：宿主代码 **0 处**（工具桥接 L3 透传若核实不足，最多 1 处且须先登记）；权限为数据行登记；产物登记统一用既有 `artifact_type` + `verification_result.kind`，**不新增 `usage` 列**。
- **科学计算原生内核（P2 暂缓，最后考虑）**：社区库 `Cangjie-TPC/scientific` 未来若启动，以独立 CLI（`science_native`）接入 `compute-bridge`，暂不进 `libs/`；**2026-12-02 决定降为 P2，当前不启动 POC、不纳入一等奖基线**，P0/P1 完成且资源允许后再评估。
- **多语言分工与技能复用**：仓颉负责骨架与边界（性能/安全/确定性/私域），Python 负责科学生态，TypeScript 负责 GenUI 与文档呈现；`research-skills` 改为「首批 ≤5 个外部技能复用适配 + 关键能力自研 + 仓颉加固」，外部技能须过六步治理，详见 `research-skill-ecosystem.md`。
- **前置调研结论（2026-12-02 已人工 confirm）**：`research.md`、`research-scientific-lib.md`、`research-skill-ecosystem.md` 三份调研全部复核通过；结论已传播到 4 个子系统的 spec/design/tasks（v1.1），接口契约保持不变。
- **总规模**：子系统 N=4 ｜ 新增表 0~1 张（优先落 JSON 字段，见 §7 RISK）｜ 语言标签集合：{cangjie, python-l3, web}
- **拆分判据与结论**：
  - 拆分时点：2026-12-01，用户要求「分析拿一等奖还缺什么并写成工程文档」。
  - 命中判据（SKILL.md「大工程拆分」）：**4 条命中** —— 任务规模（预计 110+ 条 > 40）、语言标签（cangjie + python + web + SQL ≥ 3）、交付面（4 个 ≥ 3）、上下文预算（Lean 与科学计算实现路径差异大，单轮不可收敛）。
  - 不拆会怎样：① Lean 工具链与 Python 科学栈的依赖、体积、失败模式完全不同，混在一个工程里会互相拖累；② 证据链需要独立回滚能力（评委现场演示失败时要能只关证据链不影响主流程）；③ 科研技能可独立装卸，混入宿主会破坏「一切皆技能」边界。
- **退出准则**：
  1. 全部子系统 `status=done`（或显式 `abandoned` 且有替代方案）
  2. §5 L3 主工程端到端验收 AC1~AC8 与 AC10 全绿（AC9 为 P2 可选）
  3. 各子系统闸口 `confirm` 齐备
  4. §6 变更影响面无未闭环的破坏性契约变更

---

## 2. 子系统登记表

| ID | 中文名 | feature_name | 产物目录 | 上游依赖 | 契约摘要 | 标签 | status | 闸口 | 验收档位 | 备注 |
|---|---|---|---|---|---|---|---|---|---|---|
| `lean-verification` | Lean 形式化验证插件 | `TEC-AGI-AI4S--lean-verification` | `specs/TEC-AGI-AI4S--lean-verification/` | — | v1 / 4 接口（IF-01a~d）/ 0 新表 | cangjie + python-l3 | design | research/spec 已 confirm（2026-12-03）；design 待确权 | L1+L2+L3 | BP 承诺项，当前零实现；首版限 6 类定理模板 |
| `compute-bridge` | 科学计算与数据互操作桥 | `TEC-AGI-AI4S--compute-bridge` | `specs/TEC-AGI-AI4S--compute-bridge/` | — | v1 / 5 接口（IF-02a~e）/ 0 新表 | cangjie + python-l3 | design | research/spec 已 confirm（2026-12-03）；design 待确权 | L1+L2+L3 | 复用 `python_execute` 与 Process 轨；新增会话/锁/画像；原生内核 `science_native` 为 P2 暂缓（独立 CLI，不进 `libs/`） |
| `experiment-ledger` | 实验可复现证据链 | `TEC-AGI-AI4S--experiment-ledger` | `specs/TEC-AGI-AI4S--experiment-ledger/` | `compute-bridge v1`、`lean-verification v1` | v1 / 5 接口（IF-03a~e）/ 0~1 表 | cangjie + web | design | research/spec 已 confirm（2026-12-03）；design 待确权 | L1+L2+L3 | 优先落 `long_running_task_artifact` JSON；检索不足才建表 |
| `research-skills` | 科研技能包与可信校验 | `TEC-AGI-AI4S--research-skills` | `specs/TEC-AGI-AI4S--research-skills/` | `experiment-ledger v1`、`compute-bridge v1` | v1 / 4 接口（IF-04a~d）/ 0 表 | cangjie + web | design | research/spec 已 confirm（2026-12-03）；design 待确权 | L1+L2+L3 | 首批 ≤5 外部技能复用适配 + 自研核验/评分卡；六步治理（T-RS-23~27） |

- `status` 枚举：`init` / `research` / `spec` / `design` / `task` / `code` / `test` / `done` / `abandoned` / `blocked`
- **同步时机**：子系统闸门回执后 ≤ 1 个闸口周期内回主工程更新；跨轮（revise）也要记 `round`。
- **当前阶段说明（2026-12-03）**：三份前置调研与 4 份 `spec.md` 均已人工 confirm；4 个子系统 `status` 记为 `design`，闸口为「research/spec 已 confirm；design 待确权」。18 条 IF 已全量冻结（§3.1），design/tasks 待按冻结样例收口后进入 code。

---

## 3. 集成契约汇总（全局接口表）

| 编号 | 接口/事件 | 提供方 | 消费方 | 方向 | 路径或标识 | 请求 → 响应形态 | 数据契约 | 版本 | 冻结日 | 状态 |
|---|---|---|---|---|---|---|---|---|---|---|
| IF-01a | `verifier.descriptor()` | `lean-verification` | `experiment-ledger` | 单向 | L3 `verifier.descriptor` | `()` → `VerifierDescriptor` | 无表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-01b | `verifier.verify()` | `lean-verification` | `experiment-ledger` / 技能 | 单向 | L3 `verifier.verify` | `VerifyRequest` → `VerifyResult` | 证明产物入 `long_running_task_artifact` | v1 | 已冻结（2026-12-03） | 生效 |
| IF-01c | `verifier.templates.list()` | `lean-verification` | `research-skills` | 单向 | L3 `verifier.templates.list` | `()` → `TemplateDescriptor[]` | 无表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-01d | `verifier.proof.artifact()` | `lean-verification` | `experiment-ledger` | 单向 | L3 `verifier.proof.artifact` | `runId` → `ProofArtifact` | 复用产物表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-02a | `science.kernel.create/exec()` | `compute-bridge` | `experiment-ledger` / 技能 | 单向 | L3 `kernel.create` + `kernel.exec` | `CreateRequest` → `Session`；`ExecRequest` → `KernelExecResult` | 会话元数据入 Run JSON | v1 | 已冻结（2026-12-03） | 生效 |
| IF-02b | `science.data.inspect()` | `compute-bridge` | `experiment-ledger` / `research-skills` | 单向 | 工具 `science_data_inspect` | `(path, formatHint)` → `DataProfile` | 无表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-02c | `science.env.lock()` | `compute-bridge` | `experiment-ledger` | 单向 | 工具 `science_env_lock` | `(language, requirements)` → `EnvLock` | Run 快照 JSON 字段 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-02d | `science.job.submit()` | `compute-bridge` | 外部调度器（本地/SLURM） | 单向 | CLI `sbatch` / 本地进程 | `JobSpec` → `JobHandle` | 无表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-02e | `science.plot.render()` | `compute-bridge` | `experiment-ledger` | 单向 | 工具 `science_plot_render` | `PlotSpec` → `ArtifactRef` | 产物入 `long_running_task_artifact` | v1 | 已冻结（2026-12-03） | 生效 |
| IF-03a | `experiment.run.start/finish()` | `experiment-ledger` | 宿主 / 技能 | 单向 | HTTP `/api/v1/ai4s/runs` + 内部服务 | `RunDraft` → `RunRecord` | `long_running_task_artifact`（`artifact_type='data'` + `verification_result.kind='ai4s_run'`） | v1 | 已冻结（2026-12-03） | 生效 |
| IF-03b | `experiment.run.replay()` | `experiment-ledger` | 宿主 / 管理端 | 单向 | HTTP `/api/v1/ai4s/runs/{id}/replay` | `runId` → `ReplayReport` | 读 Run 快照 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-03c | `experiment.run.diff()` | `experiment-ledger` | 宿主 / 管理端 | 单向 | HTTP `/api/v1/ai4s/runs/diff` | `(a,b)` → `DiffReport` | 只读 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-03d | `experiment.export()` | `experiment-ledger` | 宿主 / `research-skills` | 单向 | 工具 `experiment_export` | `(runId, format)` → `ArtifactRef` | 产物表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-03e | `experiment.run.query()` | `experiment-ledger` | GenUI / 管理端 | 单向 | HTTP `/api/v1/ai4s/runs` | `RunFilter` → `RunRecord[]` | 只读 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-04a | `research.citation.verify()` | `research-skills` | 外部 Crossref/DataCite | 单向 | 技能脚本 `citation_check` | `CitationRef` → `CitationVerdict` | 无表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-04b | `research.unit.check()` | `research-skills` | `experiment-ledger` | 单向 | 技能脚本 `unit_check` | `(expr, expected)` → `UnitVerdict` | 无表 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-04c | `research.eval.score()` | `research-skills` | `experiment-ledger` / 主工程验收 | 单向 | 技能脚本 `ai4s_bench` | `runId` → `ScoreCard` | 读 Run + 产物 | v1 | 已冻结（2026-12-03） | 生效 |
| IF-04d | `research.review.simulate()` | `research-skills` | 宿主 | 单向 | 技能 `peer-review-sim` | `manuscriptRef` → `ReviewReport` | 无表 | v1 | 已冻结（2026-12-03） | 生效 |

> **冻结状态（2026-12-03）**：18 条 IF 已全量冻结，请求/响应样例见 §3.1，错误码映射见 §3.2；变更须先改本表并在 §6 登记，再改实现。

### 3.1 全量接口冻结包（2026-12-03）

统一约定：宿主 REST 响应为 `{"code":0,"message":"ok","data":{...},"traceId":"..."}`；失败时 `code` 为非 0 业务码。L3 进程轨沿用 JSON-RPC 数字码（见 §3.2），由宿主/EL 转为 HTTP。字段命名遵循 uctoo-v4 小驼峰；Run/产物对象是 UMI 多端一致模型，GenUI、管理端、报告导出消费同一份 JSON。

| 接口 | 请求样例 | 响应样例 | 错误码 |
|---|---|---|---|
| IF-01a `verifier.descriptor` | `{}` | `{"version":"1.0.0","toolchain":"lean4.14.0+mathlib-2026xx","templates":["num","unit","bound","conserv","mono","error"],"ready":true}` | `-32000 toolchain_missing` |
| IF-01b `verifier.verify` | `{"runId":"uuid","theoremId":"thm_demo","templateId":"error_bound","templateVersion":"1.0.0","params":{"column":"y","tolerance":0.01},"theoremSource":"...","timeoutMs":60000}` | `{"status":"proved","theoremHash":"sha256:...","durationMs":1234,"toolchainVersion":"lean-4.14.0","cacheHit":false}` | `-32001 invalid_input` / `-32002 timeout` / `-32003 busy` |
| IF-01c `verifier.templates.list` | `{"category":"bound"}` | `[{"templateId":"error_bound","category":"bound","version":"1.0.0","description":"误差上界"}]` | `-32602 invalid_params` |
| IF-01d `verifier.proof.artifact` | `{"theoremId":"thm_demo"}` | `{"theoremId":"thm_demo","theoremHash":"sha256:...","proofHash":"sha256:...","leanVersion":"4.14.0","mathlibVersion":"2026xx","elapsedMs":1234,"status":"proved","runId":"..."}` | `-32004 artifact_missing` |
| IF-02a `kernel.create/exec` | create：`{"language":"python","requirementsRef":"sha256:..."}`；exec：`{"sessionId":"sess_1","code":"print(1)","timeoutMs":30000}` | create：`{"sessionId":"sess_1","envLock":{"pythonVersion":"3.11.9","packages":[],"envFingerprint":"sha256:..."}}`；exec：`{"seq":1,"exitCode":0,"stdout":"1\n","stderr":"","durationMs":120}` | `-32010 runtime_missing` / `-32011 session_closed` / `-32012 timeout` |
| IF-02b `data.inspect` | `{"path":"data/demo.csv","format":"csv"}` | `{"rows":1000,"cols":8,"dtypes":{"x":"float64"},"missing":{"x":0},"sample":[{"x":1.0}]}` | `-32015 path_not_allowed` / `-32016 unsupported_format` |
| IF-02c `env.lock` | `{"language":"python","requirementsRef":"sha256:..."}` | `{"pythonVersion":"3.11.9","packages":[{"name":"pandas","version":"2.2.2","sha256":"..."}],"wheelCachePath":"...","platform":"windows-x64","envFingerprint":"sha256:..."}` | `-32013 env_lock_failed` |
| IF-02d `job.submit` | `{"command":"python train.py","backend":"local","resources":{"cpu":4,"memMb":8192},"timeoutSec":3600}` | `{"jobId":"job_1","backend":"local","state":"queued"}` | `-32018 backend_unavailable` / `-32019 resource_exceeded` |
| IF-02e `plot.render` | `{"kind":"line","series":[{"x":[1,2],"y":[3,4]}],"xLabel":"x","yLabel":"y","format":"png"}` | `{"artifact":{"id":"art_1","path":"artifacts/plot.png","hash":"sha256:...","mime":"image/png"},"spec":{"kind":"line"}}` | `-32017 empty_dataset` |
| IF-03a `POST /api/v1/ai4s/runs` | `{"projectId":"proj_1","goal":"...","params":{"alpha":0.05},"envLockRef":"sha256:...","dataRefs":[{"path":"data/demo.csv","hash":"sha256:..."}],"codeCommit":"abc123","seed":42}` | `{"code":0,"message":"ok","data":{"runId":"uuid","runFingerprint":"sha256:...","schemaVersion":1},"traceId":"..."}` | `400 snapshot_invalid` / `403 permission_denied` / `409 idempotent_conflict` |
| IF-03b `POST /runs/{id}/replay` | `{}` | `{"code":0,"data":{"sourceRunId":"uuid","replayRunId":"uuid","verdict":"inconsistent","items":[{"dimension":"env","path":"env.pythonVersion","consistent":false,"old":"3.11.9","new":"3.12.1"}],"envHashBefore":"sha256:...","envHashAfter":"sha256:..."}}` | `404 run_not_found` / `409 env_mismatch` / `410 data_missing` |
| IF-03c `GET /runs/diff?a=&b=` | 查询参数 `a=uuid&b=uuid` | `{"code":0,"data":{"runA":"uuid","runB":"uuid","dimensions":{"params":[{"path":"params.alpha","consistent":true,"old":0.05,"new":0.05}],"env":[{"path":"env.pythonVersion","consistent":true}],"data":[{"path":"data.demo.csv","consistent":true}],"result":[{"path":"metrics.r2","consistent":true}],"proof":[{"path":"proof.status","consistent":true}]},"generatedAt":"2026-12-03T10:00:00Z"}}` | `403 cross_project_denied` / `404 run_not_found` |
| IF-03d `POST /runs/{id}/export` | `{"format":"pdf"}` | `{"code":0,"data":{"runId":"uuid","format":"pdf","artifactRef":{"id":"art_2","path":"exports/run.pdf","hash":"sha256:...","size":12345},"redacted":true,"degradedNotice":null}}` | `400 unsupported_format` / `500 render_fallback` |
| IF-03e `GET /api/v1/ai4s/runs` | `?projectId=proj_1&page=1&pageSize=20` | `{"code":0,"data":{"items":[{"runId":"uuid","status":"finished","runFingerprint":"sha256:..."}],"total":1,"page":1,"pageSize":20}}` | `403 permission_denied` |
| IF-04a `research.citation.verify` | `[{"doi":"10.xxxx/xxxxx","expected":{"title":"...","authors":["..."],"year":2025,"journal":"..."}}]` | `[{"doi":"10.xxxx/xxxxx","verdict":"verified","fields":{"title":"match","authors":"match","year":"match","journal":"match"},"source":"crossref","checkedAt":"2026-12-03T10:00:00Z"}]` | `invalid_doi` / `upstream_unavailable` / `offline_cache_expired` |
| IF-04b `research.unit.check` | `{"expr":"9.8 m/s^2","expectedDimension":"L/T^2"}` | `{"verdict":"consistent","dimension":"L/T^2","message":"ok"}` | `invalid_expr` |
| IF-04c `research.eval.score` | `{"runId":"uuid","rubricVersion":"v1"}` | `{"runId":"uuid","total":86,"dimensions":[{"name":"reproducibility","weight":25,"score":22,"evidence":"..."}],"degraded":false,"rubricVersion":"v1"}` | `run_not_found` / `rubric_mismatch` |
| IF-04d `research.review.simulate` | `{"manuscriptRef":{"artifactId":"art_3"}}` | `{"summary":"...","issues":[{"severity":"major","section":"methods","comment":"..."}],"disclaimer":"辅助检查，不替代引用核验、单位校核、Lean 证明与人工判断"}` | `artifact_missing` |

- 本表是跨子系统组合集成的**唯一**接口账本；新增/变更一律「先改契约 → 再改实现」。
- 方向**全部单向**（18/18）；出现双向先判为拆得不对，回 §4 找边界。
- 状态：`生效`（已冻结） / `演进中(minor)` / `破坏性变更待双侧同轮` / `已废弃`

### 3.2 错误码映射表（2026-12-03）

| JSON-RPC 数字码 | 字符串码 | HTTP | 含义 | 来源 |
|---|---|---|---|---|
| -32000 | `toolchain_missing` | 424 | Lean 工具链缺失 | LV |
| -32001 | `invalid_input` | 400 | 定理/模板输入非法 | LV |
| -32002 | `timeout` | 504 | 证明超时 | LV |
| -32003 | `busy` | 429 | 证明并发已满 | LV |
| -32004 | `artifact_missing` | 404 | 证明产物不存在 | LV |
| -32010 | `runtime_missing` | 424 | Python 运行时缺失 | CB |
| -32011 | `session_closed` | 409 | 会话已关闭 | CB |
| -32012 | `timeout` | 504 | 执行超时 | CB |
| -32013 | `env_lock_failed` | 409 | 依赖锁定失败 | CB |
| -32014 | `session_not_found` | 404 | 会话不存在 | CB |
| -32015 | `path_not_allowed` | 403 | 路径越界 | CB |
| -32016 | `unsupported_format` | 400 | 数据格式不支持 | CB |
| -32017 | `empty_dataset` | 422 | 空数据集无法绘图 | CB |
| -32018 | `backend_unavailable` | 424 | 调度后端不可用 | CB |
| -32019 | `resource_exceeded` | 429 | 资源超限 | CB |
| -32020 | `job_not_found` | 404 | 作业不存在 | CB |
| — | `snapshot_invalid` | 400 | Run 五要素不完整 | EL |
| — | `permission_denied` | 403 | 越权 | EL |
| — | `cross_project_denied` | 403 | 跨项目对比被拒 | EL |
| — | `run_not_found` | 404 | Run 不存在 | EL |
| — | `env_mismatch` | 409 | 环境指纹不一致 | EL |
| — | `data_missing` | 410 | 数据引用失效 | EL |
| — | `render_fallback` | 500 | 渲染降级 | EL |
| — | `invalid_doi` | 400 | DOI 格式非法 | RS |
| — | `upstream_unavailable` | 504 | Crossref 不可用 | RS |
| — | `offline_cache_expired` | 424 | 离线缓存过期 | RS |
| — | `rubric_mismatch` | 409 | rubric 版本不匹配 | RS |
| — | `artifact_missing` | 404 | 稿件/产物不存在 | RS |

---

## 4. 子系统依赖 DAG

```mermaid
graph LR
  CB[compute-bridge] --> EL[experiment-ledger]
  LV[lean-verification] --> EL
  EL --> RS[research-skills]
  CB --> RS
```

- 边方向 = 依赖方向（上游 → 下游）；节点 = 子系统 ID。
- **无回边自检**：拓扑序 `CB=1, LV=1, EL=2, RS=3`，编号严格递增 ✓ 无回边。
- 并行策略：`compute-bridge` 与 `lean-verification` 无相互依赖，可并行进入 design/code；`experiment-ledger` 需两者契约草案齐备后开工；`research-skills` 的技能编写可提前，但其评分卡与端到端验收须等 `experiment-ledger` 可用。

---

## 5. 组合集成验收基线

> **各子系统不得只跑自己的单测就报 done** —— L2 是硬档位，不是加分项。

| 档位 | 谁执行 | 在什么样的合并态上跑 | 通过判据 |
|---|---|---|---|
| **L1** 单子系统自测 | 子系统自身 test 步 | 本子系统 | 自身 spec 每条验收条件通过；P0 清零 |
| **L2** 跨子系统集成 | 下游子系统 test 步 | 与**已 done 的上游**合并后的运行态 | 各 contract 冒烟用例全绿；跨边界数据一致性校验通过 |
| **L3** 主工程端到端 | 主工程 test 步 / 总装验收 | 全量已 done 子系统在宿主上跑起 | AC1~AC8、AC10 全绿 + 权限/审计复核（AC9 为 P2 可选） |

### 5.1 L3 端到端验收（AC1~AC10；AC9 为 P2 可选）

| 编号 | 场景 | 通过判据 |
|---|---|---|
| AC1 | 可复现：同一 Run 复跑 | 两次运行参数/数据版本/环境锁一致，差异报告为空 |
| AC2 | 可展示：GenUI 科研卡片 | 曲线/公式/对照表三类卡片可交互，动作回传进入下一轮 |
| AC3 | 可验证：Lean 证明通过 | 生成的定理在 L3 插件内 120 秒内返回 `proved`，产物可下载 |
| AC4 | 可验证：Lean 证明失败降级 | 定理不成立时返回 `failed` + 反例/错误定位，主流程不中断 |
| AC5 | 科学计算：真实数据读取 | 对 ≥ 100MB CSV/Parquet 完成画像与统计，输出可复核 |
| AC6 | 审计导出：报告 | 一键导出 PDF 与 LaTeX，含 Run 快照、图表、证明状态 |
| AC7 | 权限：越权访问 Run | 无权限用户查询他组 Run 返回 403，审计日志留痕 |
| AC8 | 离线：断网演示 | 断网环境下 AC1~AC5 全部可跑（Crossref 校验降级为本地缓存并明确标注） |
| AC9 | 原生数值内核（P2 可选，不计入基线） | 断网下 `science_native` 完成统计/线代/FFT/ODE 与 PNG/SVG 绘图；10 组基准最大相对误差 ≤1e-9；宿主 `cjpm.toml`/PATH 无改动 |
| AC10 | 外部技能治理（P1，可先为 0） | 外部技能复用为 P1，首批 0~5 个，允许为 0；P0 只上线自研四件套（引用三态核验、单位校核、评分卡、演示沙盘）。凡采用外部技能须有 `SkillProvenance` 与六步证据，未治理技能不被 `research-skills` 暴露为工具（插件侧白名单，宿主不感知）；平台内置能力不计入复用率 |

### 5.2 L2 最小冒烟清单（跨边界）

1. `compute-bridge` → `experiment-ledger`：读取数据集并执行统计，Run 记录中出现 `data_profile` 与 `env_lock` 字段。
2. `lean-verification` → `experiment-ledger`：一次 `verifier.verify` 后，Run 详情可查看定理源码、证明状态与耗时。
3. `experiment-ledger` → `research-skills`：评分卡对同一 Run 给出稳定分数，重复执行分数一致。
4. **异常**：Lean 工具链缺失时发起证明 —— 返回 `toolchain_missing`，Run 标记 `degraded`，报告明确标注「未验证」，不伪造通过。
5. （P2 可选）`compute-bridge` 原生内核 → `experiment-ledger`：一次 `backend=science_native` 统计后，Run 快照含 `backend`、`envFingerprint`、`numericCheck`；原生缺失时自动回退并标注 `backend=python`。
6. `research-skills` 治理 → 工具列表：未通过治理的外部技能不可见；授权国产源不可用时，报告标注降级为 Crossref/本地缓存。

- **环境/数据前置**：宿主已起 ✓/✗ ｜ DB 迁移已执行 ✓/✗ ｜ Lean 工具链离线包就位 ✓/✗ ｜ Python 科学栈就位 ✓/✗ ｜ `science_native` 离线包就位 ✓/✗
- 任何子系统报 done 时若 L2 未跑，主工程闸口**不予确认**（硬闸）。

---

### 5.3 R2/R3 闸口确认单

| 项 | 状态 | 证据 |
|---|---|---|
| 主工程 `usage` 旧口径清理 | 已完成 | `research.md` §4.5、本文件 §1 |
| T-LV-01 L3 工具透传硬闸 | 已完成（任务化） | `lean-verification/tasks.md` T-LV-01 |
| EL 容差统一 + `runFingerprint` 入 spec | 已完成 | `experiment-ledger/spec.md` §6.1、`tasks.md` T-EL-09 |
| 18 条 IF 全量冻结样例 + 错误码映射 | 已完成（2026-12-03） | 本文件 §3.1 / §3.2 |
| 4 份 spec 人工 confirm | 已完成（2026-12-03） | 本文件 §2 `status=design` |
| `/design` 章节编号合并 | 待办（非阻塞，code 前完成） | 4 份 design 的第二套编号 |
| 其余 IF 子接口样例 | 已完成 | 18/18 见 §3.1 |

## 6. 变更影响面

| 日期 | 变更子系统 | 变更类型 | 影响子系统 | 是否需回归 L2 | 关联任务号 | 登记人 |
|---|---|---|---|---|---|---|
| 2026-12-01 | 主工程 | 初始拆分（新建 4 子系统） | `lean-verification`、`compute-bridge`、`experiment-ledger`、`research-skills` | 是（后续全部） | 见各子系统 tasks | 主工程闸口 |
| 2026-12-02 | 主工程 | 调研结论传播（minor，不改契约） | `compute-bridge`、`research-skills`（LV/EL 仅头部确认） | 否（实施后回归 L2） | T-RS-23~27；T-CB-24~28（P2，不计入） | 主工程闸口 |

- `契约 major` 的行必须同时满足：双侧同轮完成 + §3 状态改为「待双侧同轮」+ 关闭后回写本行。
- 未登记就改代码 = 契约漂移，在子系统 `test-report.md` 缺陷分级里**升 P0**。

---

## 7. 风险与已知偏差

| 类型 | 描述 | 影响 | 缓解 | 归属子系统 |
|---|---|---|---|---|
| 交付风险 | Lean 工具链体积大、离线安装慢 | 现场演示失败 | 预置二进制 + 校验和 + 一键离线安装脚本，演示机提前预装 | `lean-verification` |
| 可信度风险 | 评委质疑「只证明了玩具定理」 | 技术先进性打折 | 每个定理模板绑定真实科研产物，报告展示「定理—数据—结论」三联 | `lean-verification` / `research-skills` |
| 依赖风险 | Python 科学栈版本冲突 | 复跑结果不一致 | 强制 `env_lock` 落 Run，复跑前校验锁文件，不一致即拒绝并提示 | `compute-bridge` / `experiment-ledger` |
| 数据风险 | 科研数据涉密或不可外传 | 合规问题 | 默认本地执行、数据不出域；示例仅用公开数据集 | `compute-bridge` |
| 铁律 9（复用优先） | 拟新增 Run 表 | 可能过度建表 | 优先落 `long_running_task_artifact` JSON；仅当检索/唯一性不足才建轻量表并论证 | `experiment-ledger` |
| 契约漂移 | 证明产物结构与 Run 结构单边改动 | 证据链断裂 | 先改 §3 契约再改实现；冻结后按版本号演进 | 主工程 / 全子系统 |
| 进度风险 | 决赛窗口紧 | 功能未完工 | P0 只做 AC1~AC5，P1 做 AC6~AC8；材料侧并行准备 | 主工程 |
| 已知偏差 | GenUI 科研模板尚未沉淀 | 展示效果依赖临场 | 先固化 4 类模板卡片，纳入 `research-skills` 演示沙盘 | `research-skills` |
| 交付形态漂移 | 新能力被直接写进宿主 `src/` 而非技能/插件 | 破坏热插拔与「一切皆技能」，违背本工程红线 | 每个子系统 test 步核对 `git status` 的 `src/` 新增文件；非公共基础设施的新增一律回退为技能实现；确需进宿主的先走 §6 登记 | 主工程 / 全子系统 |
| L3 工具透传未核实 | `plugin_agent_tools.cj` 目前只见插件管理工具，未见通用 L3 业务工具透传 | Lean 验证工具可能无法自动装配给 Agent | T-LV-01 作为硬闸：先产出「支持/不支持 + 文件行号 + 最小调用链」；不支持则登记 §6 并评估 REST 兜底；未核实前不得在 tasks 中默认已装配 | `lean-verification` / 主工程 |
| 外部技能供应链 | 引入的科研技能可能含提示注入、恶意脚本或不清晰许可 | 数据外泄、越权执行、合规风险 | 六步治理（许可→安全扫描→依赖审计→适配→私有固化→自有评测）；只从上游原仓引入并锁 commit；默认全拒 + L3 隔离 | `research-skills` |
| 上游无评估 | 外部科研技能库自述未做任务级评估 | 能力被高估，现场演示翻车 | 只采信自有 AI4S-Bench 评分卡；上游结论仅作参考 | `research-skills` |
| 原生内核打包（P2，当前不启用） | `science_native` 依赖 OpenBLAS/LAPACKE/matplot++/gnuplot，Windows DLL 与环境变量敏感 | 演示机启动失败或体积超限 | P2 启动前先做 POC；独立进程 + 清单哈希 + 断网自检；未验证平台默认 Python 后端；不进 `libs/`/不改 PATH | `compute-bridge` |
| 平台能力误判 | 把 WorkBuddy/BioNexus 等平台内置应用当作可复用技能 | 能力虚标，被追问无法交付 | 技能清单三分类；平台内置不计入复用率；只作对标与连接器目标 | `research-skills` |
| 国产数据授权 | 万方/维普/知网需商务授权，周期与成本不确定 | 演示数据源缺失 | 提前商务接触；未授权时回退 Crossref/公开源并标注降级 | `research-skills` |

---

## 8. 修订记录

| 日期 | 版本 | 触发来源 | 改动摘要 | 影响面 | 主工程闸口 |
|---|---|---|---|---|---|
| 2026-12-01 | v1.0 | 用户要求分析 TEC-AGI 一等奖缺口并撰写工程文档 | 建立主工程与 4 子系统：Lean 验证、科学计算桥、实验证据链、科研技能包；§3 登记 18 条单向接口草案；§4 依赖 DAG；§5 L3 验收 AC1~AC8 与 L2 冒烟 4 条；§7 登记 8 项风险 | 全子系统 | 待 confirm |
| 2026-12-01 | v1.1 | 用户复核交付形态 | 增加 §1「交付形态红线」与「宿主改动预算=0」；§7 新增「交付形态漂移」风险；统一 4 个子系统 design/tasks 的措辞为「技能/插件声明、宿主零代码改动」，并标注 L3 工具桥接为唯一待核实的公共基础设施候选 | 全子系统 | 待 confirm |
| 2026-12-02 | v1.2 | 用户提供仓颉 scientific 库并要求评估 | 新增 `research-scientific-lib.md`（能力对照/三条路线/六道门槛/POC 判据）；§1 增补「科学计算原生内核候选」，明确以独立 CLI 接入 CB、暂不进 `libs/`；修正 research.md 交付形态表述为 L3 进程插件轨 | `compute-bridge`（POC 后修订） | 待 confirm |
| 2026-12-02 | v1.3 | 用户补充多语言架构与科研技能生态复用方向 | 新增 `research-skill-ecosystem.md`（标准现状/生态盘点/可复用映射/语言分工矩阵/治理六步/风险与验收）；§1 增补多语言分工与「复用优先 + 仓颉加固」；§7 增加外部技能供应链与上游无评估两条风险 | `research-skills`（下一轮 spec/tasks 修订） | 待 confirm |
| 2026-12-02 | v1.4 | 三份前置调研人工复核通过，要求全面更新系列文档 | ① §1 登记调研已 confirm；② §2 四子系统 `status` research→spec、闸口改为「research 已 confirm；spec 待确权」；③ §5 新增 AC9（原生内核）/AC10（外部技能治理），L3 基线扩至 AC1~AC10，L2 冒烟增 2 条；④ §6 登记调研传播；⑤ §7 增 3 条风险（原生打包/平台能力误判/国产数据授权）；⑥ 同步 CB/RS 的 spec/design/tasks v1.1 | 全子系统（CB/RS 实质更新） | 待 confirm |
| 2026-12-02 | v1.5 | 用户决定 scientific 库降为低优先级 | AC9 与 T-CB-24~28 标记 P2 暂缓、不计入一等奖基线；L3 基线改为 AC1~AC8 + AC10；CB spec/design/tasks 升 v1.2 并标注 P2；原生内核风险标注当前不启用 | `compute-bridge`（P2） | 待 confirm |
| 2026-12-02 | v1.6 | 第三方独立评审（5 份 `review.md`） | 采纳 P0/P1：①4 个 spec 标题统一为 `4. DFX约束`；②全库 `usage=...` 改为 `artifact_type + verification_result.kind`；③`doc-helper` 降为摘要，PDF/LaTeX 归 EL 渲染器；④治理过滤改为插件侧白名单、宿主零改动；⑤L3 工具透传列为 T-LV-01 硬闸；⑥补 EL Run 指纹/容差/降级文案、CB EnvLock/数据基线/PlotSpec 映射、RS 评测集/首批技能/缓存降级、LV 反玩具定理/离线清单；⑦tasks 增加角色约定 | 全子系统 | 待 confirm；design 章节编号合并与 IF 请求/响应样例冻结列为后续 |
| 2026-12-02 | v1.7 | 第二轮独立评审 | ①主工程 `usage` 旧口径清零；②T-LV-01 改为透传核实任务并串联 T-LV-11；③EL 容差统一 1e-6+1e-9，`runFingerprint` 回写 spec，`.tex` 改为“≤5 秒生成、不要求现场编译”；④新增 §3.1 四个核心 IF 冻结样例与错误码；⑤新增 §5.3 R2 闸口确认单；⑥RS 评测集统一 ≥12、治理线入 DAG、补角色映射；⑦LV 缓存键补 mathlibVersion；⑧`status` 维持 spec，待人工 confirm | 全子系统 | spec 待人工 confirm |
| 2026-12-03 | v1.8 | 第三轮独立评审 + 用户确认 4 份 spec | ①修正 §3.1 方法与字段：`verifier.descriptor` / `kernel.create+exec` / `research.citation.verify[]`；②18 条 IF 全量样例冻结并将 §3 状态改为“已冻结（2026-12-03）/生效”；③新增 §3.2 错误码映射（-320xx ↔ 字符串 ↔ HTTP）；④`snapshotHash` 统一为 `runFingerprint`；⑤§2 `status` spec→design，人工 confirm 已登记；⑥EL 角色映射与 PDF/LaTeX 任务改 `python-l3`；⑦§5.3 确认单更新 | 全子系统 | design 待确权；章节编号合并列为 code 前唯一收尾 |
| 2026-12-03 | v1.9 | 第四轮独立评审 | ①IF-01b 补 `runId`/`params`/`templateVersion`，响应改 `theoremHash/durationMs`；②IF-03b 改 `sourceRunId/verdict/items/envHashBefore/After`；③IF-03c 改五维 `dimensions`；④IF-03d 补 `runId/artifactRef/redacted/degradedNotice`；⑤`EnvLock` 统一 `envFingerprint`（整锁 canonical 哈希）与 `pythonVersion`；⑥LV `runId` 只做格式校验+落库关联，不反向查 EL；⑦AC10 外部技能降为 P1（允许 0），P0 先自研四件套 | 全子系统 | 文档卫生项（章节编号/角色列）留待 code 前 |

---

> 配套：各子系统另有 `spec.md` / `design.md` / `tasks.md`；
> 本文件只做**目录与集成口径**，不重复子系统内部设计（铁律 15）。
