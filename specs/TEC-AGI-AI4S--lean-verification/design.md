# 技术设计：Lean 形式化验证插件（lean-verification）

> 关联需求：`spec.md`（REQ 见 §5）
> 关联主工程：`specs/TEC-AGI-AI4S/SPECS_INDEX.md`
> 日期：2026-12-01 · 版本 v1.0 · 状态：草稿
> 约束：仓颉代码须经 `cangjie-coder`；AI 不运行 `cjpm build`；不修改 `src/app/` 冻结区。

---

## 一、需求与存量功能关系分析

### 1.1 已实现功能（可直接复用）

| 需求功能 | 存量功能 | 代码位置 | 匹配度 |
|---|---|---|---|
| 插件以独立进程运行、JSON-RPC 通信 | L3 进程轨客户端 | `src/app/services/lrt/lrt_plugin_client.cj` | 100% |
| 进程型插件工程脚手架 | Process 插件模板 | `src/plugin/tools/plugingen/templates/SKILL.process.md.tpl` | 100% |
| 插件清单声明与依赖排序 | `plugins.yaml` 解析 | `src/plugin/plugin_config_parser.cj:25-60` | 100% |
| 插件工具暴露给 Agent | 插件工具桥（既有，不改代码） | `src/plugin/plugin_agent_tools.cj` | 部分（**闸口前置**：T-LV-01 必须先给出「支持/不支持 + 文件行号 + 最小调用链」；未产出证据前不得默认工具已装配；若不足，属宿主公共基础设施扩展，须在 SPECS_INDEX §6 登记） |
| 工具描述 schema 供 LLM 选择 | `Tool` 接口 | `src/core/tool/tool.cj:12-57` | 100% |
| 产物落库 | 任务产物 DAO | `src/app/dao/uctoo/LongRunningTaskArtifactDAO.cj` | 部分（用 `artifact_type` + `verification_result.kind`，无 `usage` 列） |
| 调用审计 | 执行证据记录 | `src/interaction/execution_evidence_recorder.cj:11-60` | 部分（缺证明专属字段） |
| 技能目录交付 | 技能加载与适配 | `src/skill/skill_to_tool_adapter.cj:13-80` | 100% |

### 1.2 需要扩展的功能

| 需求功能 | 存量功能 | 扩展方向 | 复用度 |
|---|---|---|---|
| 证明结果留痕 | 执行证据链 | 在 `ExecutionEvidence` 之外，以产物 JSON 记录定理源码/哈希/版本 | 部分 |
| 插件工具描述 | 插件清单 + `SKILL.md` | 声明 `lean_verify` / `lean_templates`，由既有适配器自动装配 | 100%（不改宿主代码） |
| 健康指标 | 宿主日志 | 增加 `ready/queue/inflight/cache_hit_rate` 字段 | 部分 |

### 1.3 需要新增的功能

| 需求功能 | 为什么复用不成立 | 新增范围 |
|---|---|---|
| Lean 语义与证明执行 | 既有插件轨只提供进程容器，不含 Lean 编译/证明语义 | L3 插件服务端 `verifier_server`（Python 侧驱动 Lean） |
| 定理模板库 | 代码库内无任何定理模板 | `templates/*.json` 六个模板 |
| 证明缓存 | 无「定理哈希 + 工具链版本」缓存键模型 | 插件内 LRU + 产物表回填 |
| 断言—数据绑定 | 无把 Run 参数映射进定理的机制 | 模板参数渲染器 |

### 1.4 复用结论

进程隔离、清单解析、工具暴露、产物落库、审计留痕五条链路全部复用，复用率约 70%。仅「Lean 语义层 + 模板库 + 缓存」必须新建，且全部收敛在 `skills/lean-verification/` 与一个 L3 插件工程内，**不改宿主任何代码**。

---

## 二、增量设计方案

### 2.1 实现模型

```
既有工具列表（由插件声明自动装配，宿主零代码改动）
  └─ lean_verify / lean_templates（经既有 plugin_agent_tools 桥接）
        │ JSON-RPC over stdio
        ▼
L3 进程插件 skills/lean-verification/
  ├─ server.py        协议分发、并发闸门、超时、缓存
  ├─ renderer.py      模板 + 参数 → 定理源码
  ├─ lean_runner.py   子进程调用 lean，采集 stdout/stderr
  └─ templates/       num/unit/bound/conserv/mono/error 六类 JSON
        │ 本地进程
        ▼
Lean 工具链（离线预置，路径白名单）
```

- 插件不直接写数据库；产物流经宿主既有 CRUD API 写入 `long_running_task_artifact`（宿主不新增代码），保持「插件无 DB 凭据」的安全边界。
- 证明执行为阻塞式，插件内用信号量控制并发 2；超时由 `subprocess` 强杀。

### 2.2 接口设计

| 方法 | 请求 | 响应 | 错误 |
|---|---|---|---|
| `verifier.descriptor` | `{}` | `{version, toolchain, templates, ready}` | `-32000 toolchain_missing` |
| `verifier.templates.list` | `{category?}` | `TemplateDescriptor[]` | `-32602 invalid_params` |
| `verifier.verify` | `VerifyRequest` | `VerifyResult` | `-32001 invalid_input` / `-32002 timeout` / `-32003 busy` |
| `verifier.proof.artifact` | `{theoremId}` | `ProofArtifact` | `-32004 artifact_missing` |

- 幂等：`theoremHash + leanVersion + mathlibVersion + templateVersion` 决定缓存键，命中直接返回并置 `cacheHit=true`。
- 所有响应统一 `{code, message, data}` 包裹，`code=0` 表示业务成功。

### 2.3 数据模型

- **不新建表**。证明产物写 `long_running_task_artifact`：`artifact_type='proof'`，`verification_status='passed'/'failed'`，`verification_result` 存 `ProofArtifact` JSON（含 `kind='ai4s_proof'`、定理、哈希、Lean 版本、耗时）。
- 不新增 `usage` 列：既有表无此字段；`kind` 等语义全部放入 `verification_result` JSON，避免 DDL 变更。
- 模板库为只读数据文件，随插件目录分发，不入库。

### 2.4 进度与可观测

- 结构化日志：`plugin`、`theorem_id`、`run_id`、`status`、`duration_ms`、`cache_hit`、`toolchain_version`。
- 指标：`ready`、`queue_depth`、`inflight`、`fail_count_1h`、`cache_hit_rate`、`template_load_errors`。
- 长证明通过宿主 LRT 事件通道推送阶段：`compiling` → `proving` → `done`。

### 2.5 人在回路

1. 决赛演示前，管理员确认工具链离线包已安装且版本匹配（闸口一）。
2. 证明 `failed` 时，由科研人员判断是「断言错误」还是「模板不适配」；若为后者，走模板提案流程，不在现场改代码。
3. 新增模板须经评审：至少一个真实 Run 的断言可被该模板形式化。

### 2.6 防回退约束

- 禁止：未执行即返回 `proved`；`failed`/`timeout` 被改写为通过；降级状态展示证明徽标。
- 判据：任意 `proved` 结果必须能凭 `ProofArtifact` 在同版本工具链复算一致；联调时随机抽 3 条做复算。
- 禁止：插件打开网络端口、读取白名单外路径。
- 判据：静态检查 + 运行时端口扫描为空。

---

## 1. 设计概述

### 1.1 设计目标

在 120 秒内对六类科研断言给出可复算的机器证明结论，并让结论以证据形式进入实验记录与报告。

### 1.2 设计原则

最小语义面（六类模板）、进程隔离、无网络、失败显式化、产物可复算。

### 1.3 技术选型

| 组件 | 技术选型 | 说明 |
|---|---|---|
| 宿主 | 仓颉 runtime | 复用既有 Tool/插件体系 |
| 插件服务端 | Python（L3 进程轨既有形态） | 驱动 Lean，便于快速适配 |
| 证明器 | Lean 4 | 离线二进制，版本锁定 |
| 产物 | PostgreSQL JSON（既有产物表） | 不新建表 |

## 2. 系统架构

### 2.1 架构图

见 §2.1 实现模型。

### 2.2 模块划分

协议层（server）、渲染层（renderer）、执行层（lean_runner）、数据层（templates）、缓存层（cache）。

### 2.3 组件交互

宿主工具 → 插件协议层 → 渲染/执行 → 返回结果 → 宿主写产物 → 证据链读取。

## 3. 详细设计

### 3.1 协议层

- 单连接串行读、线程池执行、信号量限流。
- 每个请求携带 `request_id`，响应原样回传，便于宿主关联。

### 3.2 渲染层

- 模板 JSON 定义 `paramsSchema` 与 `theoremTemplate`，采用占位符替换。
- 替换后做字符白名单校验与长度校验，拒绝 `import`、`open`、`IO.` 等危险片段。

### 3.3 执行层

- 先 `lean --check` 编译，再执行证明脚本；两段分别计时。
- 超时强杀进程组，避免僵尸；采集部分输出作为诊断。

## 4. 数据设计

`ProofArtifact` JSON 字段见 spec §6.3；存储键：`runId` + `theoremId`。

## 5. API 设计

见 §2.2；对外 HTTP 不新增，全部经 L3 插件方法与既有工具装配暴露，宿主零代码改动。

## 6. 接口设计

- 内部：插件 ↔ Lean 进程（stdio）。
- 外部：插件 ↔ 宿主（JSON-RPC over stdio）。

## 7. 安全设计

权限数据登记 `lean:verify`（数据行，非宿主代码）；默认全拒；工具链路径白名单；无网络；源码字符白名单；全量审计。

## 8. 性能设计

模板预加载；缓存 24 小时；并发 2；冷启动探测结果缓存 5 分钟。

## 9. 部署设计

随 ASR 发布包提供 `lean-offline/` 目录与校验和；安装脚本校验后解压至固定路径；演示机预装。

## 10. 附录

### 10.1 参考文档

主工程 `research.md`、`specs/genui-chat-integration/spec.md`、`skills/uctoo-dev-manual/`。

### 10.2 变更历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| 1.0 | 2026-12-01 | 主工程 | 初始版本 |
