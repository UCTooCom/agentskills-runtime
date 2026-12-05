# 技术设计：实验可复现证据链（experiment-ledger）

> 关联需求：`specs/TEC-AGI-AI4S--experiment-ledger/spec.md`
> 关联主工程：`specs/TEC-AGI-AI4S/SPECS_INDEX.md`
> 日期：2026-12-01 · 版本 v1.0 · 状态：草稿
> 约束：仓颉代码经 `cangjie-coder`；AI 不运行 `cjpm build`；优先插件化，不改 `src/app/` 冻结区。

---

## 一、需求与存量功能关系分析

### 1.1 已实现功能（可直接复用）

| 需求功能 | 存量功能 | 代码位置 | 匹配度 |
|---|---|---|---|
| 产物持久化 | 任务产物 DAO | `src/app/dao/uctoo/LongRunningTaskArtifactDAO.cj` | 部分（可承载 Run JSON） |
| 任务与项目关联 | 任务 DAO / SDD 项目 DAO | `src/app/dao/uctoo/AgentTasksDAO.cj`、`SddProjectsDAO.cj` | 部分 |
| 审计留痕 | 执行证据 | `src/interaction/execution_evidence_recorder.cj:11-60` | 部分（需 Run 维度） |
| 权限 | 行级权限配置 | `src/app/core/PermissionConfig.cj:12-31` | 部分 |
| 路由暴露 | 外部插件路由网关 | `src/plugin/external_plugin_route_gateway.cj`、`plugin_route_scanner.cj` | 100%（路由通道）；Run 维度权限/审计需登记/扩展 |
| 插件工程 | process 轨脚手架 | `src/plugin/tools/plugingen/templates/SKILL.process.md.tpl` | 100% |
| 文档摘要 | `doc-helper` 技能 | `skills/doc-helper/` | 仅摘要/文本预处理（不做 PDF/LaTeX） |
| 可视化 | GenUI 卡片契约 | `specs/genui-chat-integration/spec.md` | 部分（需科研模板） |
| 接口规范 | REST/错误响应规范 | `docs/uctoo-v4/uctoo-v4-api-specification.md` | 100% |

### 1.2 需要扩展的功能

| 需求功能 | 存量功能 | 扩展方向 | 复用度 |
|---|---|---|---|
| Run 快照 | 产物表 JSON | `artifact_type='data'` + `verification_result.kind='ai4s_run'`，定义快照 schema | 部分 |
| 审计事件 | 执行证据 | 增加 `action`（created/replayed/exported/denied） | 部分 |
| 报告导出 | 本插件渲染器 | 基于 `ReportModel` 新增 PDF/LaTeX 模板与脱敏步骤 | 新增 |
| 权限 | 行级权限 | 增加「项目内可见」判定 | 部分 |

### 1.3 需要新增的功能

| 需求功能 | 为什么复用不成立 | 新增范围 |
|---|---|---|
| 一键复跑 | 既有 LRT 无「按快照还原并比对」语义 | 复跑编排器（插件内） |
| 差异对比 | 无五维差异模型 | Diff 引擎 |
| 审计包 | 无第三方可读导出格式 | 审计包组装器 |
| 降级标记 | 既有状态机无 degraded 语义 | Run 扩展字段 |

### 1.4 复用结论

持久化、权限、审计、路由、文档渲染五条链路复用，复用率约 65%。新增集中在 Run 快照 schema、复跑/差异/导出编排，全部收敛在 `skills/experiment-ledger/` 插件内；宿主零代码改动，仅登记权限数据行，**不新增表**。

---

## 二、增量设计方案

### 2.1 实现模型

```
GenUI / 管理端 / research-skills
        │ HTTP /api/v1/ai4s/runs*
        ▼
宿主 external_plugin_route_gateway（既有）
        │ 路由转发
        ▼
skills/experiment-ledger/（L3 进程插件）
  ├─ run_service.py       创建/查询/状态机
  ├─ replay_service.py    复跑编排 + 一致性判定
  ├─ diff_engine.py       五维差异
  ├─ export_service.py    GenUI/PDF/LaTeX/审计包
  └─ redactor.py          脱敏
        │ 宿主 CRUD API（不直连 DB）
        ▼
long_running_task_artifact（artifact_type=data/report + verification_result.kind=ai4s_run/ai4s_report）
```

- 插件不持有数据库凭据，统一经宿主既有 CRUD API 读写产物表，符合 uctoo-v4 与插件隔离边界。
- 复跑通过调用 `compute-bridge` 的既有工具完成执行，再由 `lean-verification` 复验。

### 2.2 接口设计

| 方法 | 路径 | 请求 | 响应 | 错误 |
|---|---|---|---|---|
| POST | `/api/v1/ai4s/runs` | `RunDraft` | `RunRecord` | 400 缺字段 / 409 幂等冲突 |
| GET | `/api/v1/ai4s/runs` | 查询参数 | `RunRecord[]` | 403 |
| GET | `/api/v1/ai4s/runs/{id}` | — | `RunRecord` | 403/404 |
| POST | `/api/v1/ai4s/runs/{id}/replay` | `{}` | `ReplayReport` | 409 `env_mismatch` / 410 `data_missing` |
| GET | `/api/v1/ai4s/runs/diff?a=&b=` | — | `DiffReport` | 403/404 |
| POST | `/api/v1/ai4s/runs/{id}/export` | `{format}` | `ExportArtifact` | 500 `render_fallback` |

- 幂等：`POST /runs` 以 `projectId + goal + paramsHash` 在 5 秒窗口内幂等；复跑以 `sourceRunId + envHash` 幂等 10 分钟。
- 所有响应遵循 uctoo-v4 统一结构与错误码。

### 2.3 数据模型

- **不新建表**：Run 快照写 `long_running_task_artifact`（`artifact_type='data'`，`verification_result.kind='ai4s_run'`），导出产物写 `artifact_type='report'`、`verification_result.kind='ai4s_report'`；不新增 `usage` 列。
- 若后续需要按 `projectId + createdAt` 高频检索，先在既有表加组合索引（增量 DDL），仍不新建表。
- `schemaVersion` 随快照 JSON 存放，读取时做向后兼容升级。

### 2.4 进度与可观测

- 日志：`run_id`、`action`、`operator`、`duration_ms`、`result`。
- 指标：`runs_created`、`runs_degraded`、`replay_total`、`replay_mismatch`、`export_total`、`export_fail`、`denied_total`。
- 复跑与导出为长任务时，接入 LRT 事件通道推送阶段。

### 2.5 人在回路

1. 课题负责人在导出对外报告前确认降级说明与脱敏结果（闸口一）。
2. 管理员配置保留期（默认 180 天）与可导出格式白名单（闸口二）。
3. 复跑不一致时，由负责人裁决「环境漂移」还是「结论不成立」，并写入 Run 备注（闸口三）。

### 2.6 防回退约束

- 禁止：创建后修改五要素；禁止无环境校验的复跑；禁止未脱敏导出；禁止三形态报告数据不一致。
- 判据：任意 Run 的哈希在多次读取中不变；依赖升级后复跑必须返回 `env_mismatch`；导出文本扫描无绝对路径；抽样 3 个数值三形态一致。
- 禁止：把 `failed`/`timeout` 的证明状态在报告中显示为通过。

---

### 2.7 Run 身份、指纹与差异判定

- **runId**：UUID v4，全局唯一；不复用内容哈希作为主键。
- **runFingerprint**：`sha256(canonical(params) + dataVersion + envFingerprint + codeCommit + seed)`，用于判定「两次执行是否同一实验」。
- **复跑**：生成新的 `replayRunId`，保留 `originalRunId`；`DiffReport` 比较 `originalRunId` 与 `replayRunId`，不把复跑结果覆盖原 Run。
- **差异容差**：标量相对误差 ≤1e-6 且绝对误差 ≤1e-9；表格要求列名与行数一致、逐单元格按标量规则；图像要求分辨率一致；证明状态（`proved/failed/timeout/toolchain_missing`）必须完全一致，不可容差。
- **性能前提**：演示机配置、10 张图表、A4 报告下，PDF ≤30 秒；`.tex` 生成 ≤5 秒，不要求现场编译 LaTeX。
- **固定降级文案**：首页按实际情况输出「本 Run 未执行 Lean 证明验证」「本 Run 的 Crossref 校验降级为本地缓存」「本 Run 的差异超过设定容差」三者之一或组合。

## 1. 设计概述

### 1.1 设计目标

让「一次实验」成为可点击、可复跑、可导出的不可变证据单元，并在 30 秒内产出可交给评委的 PDF 报告。

### 1.2 设计原则

快照不可变、复跑先校环境、导出先脱敏、降级必显式、三形态同源。

### 1.3 技术选型

| 组件 | 技术选型 | 说明 |
|---|---|---|
| 宿主 | 仓颉 runtime | 插件路由与 CRUD |
| 插件 | Python（L3 进程轨） | 编排与模板渲染 |
| 存储 | PostgreSQL JSON（既有产物表） | 不新建表 |
| 报告 | HTML→PDF / LaTeX 模板 | 本插件新增渲染器；`doc-helper` 仅摘要 |

## 2. 系统架构

见 §2.1。

## 3. 详细设计

### 3.1 Run 服务

- 创建：校验五要素 → 计算 `runFingerprint` → 写产物 → 返回 `runId`。
- 状态迁移：只允许单向；每次迁移写审计事件。
- 查询：按项目与时间过滤，默认只返回当前用户可见范围。

### 3.2 复跑服务

- 步骤：读快照 → 校验 `envLock` → 调 `compute-bridge` 执行 → 调 `lean-verification` 复验 → 逐项比对。
- 比对维度：参数、环境、数据、结果、证明；结果比对用「数值容差 + 结构一致性」双判据。

### 3.3 差异引擎

- 递归比较 JSON，输出路径化差异（JSON Pointer），限制最大条目 2000，超出则汇总计数。

### 3.4 导出服务

- 统一 `ReportModel`：元信息、目标、方法与参数、数据画像、图表、统计、证明状态、复跑结论、降级声明。
- GenUI 卡片、PDF、LaTeX 三种渲染器全部消费 `ReportModel`，保证同源。
- 脱敏：路径映射表 + 正则密钥检测（`sk-`、`AKIA`、长十六进制串）。

## 4. 数据设计

见 spec §6；快照 JSON 键：`run:<runId>`；报告键：`report:<runId>:<format>:<version>`。

## 5. API 设计

见 §2.2；全部挂 `/api/v1/ai4s`，遵循 uctoo-v4 REST 规范与分页约定。

## 6. 接口设计

- 外部：IF-03a~e；下游调用 IF-01b（证明）、IF-02a/e（执行与绘图）。
- 内部：插件内模块调用，不跨进程暴露。

## 7. 安全设计

项目级行权限；导出脱敏；审计不可删；能力 `ai4s:run`、`ai4s:export`、`ai4s:replay` 分别登记；审计角色默认只读。

## 8. 性能设计

快照 ≤1 MB；报告图表采样；导出异步化；列表查询强制分页（默认 20，上限 100）。

## 9. 部署设计

随 ASR 发布包安装；依赖 PostgreSQL 与宿主 CRUD API；无额外中间件。

## 10. 附录

### 10.1 参考文档

`docs/uctoo-v4/uctoo-v4-api-specification.md`、`specs/genui-chat-integration/spec.md`、`skills/doc-helper/SKILL.md`。

### 10.2 变更历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| 1.0 | 2026-12-01 | 主工程 | 初始版本 |
