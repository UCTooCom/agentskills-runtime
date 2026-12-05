# 技术设计：科学计算与数据互操作桥（compute-bridge）

> 关联需求：`specs/TEC-AGI-AI4S--compute-bridge/spec.md`
> 关联主工程：`specs/TEC-AGI-AI4S/SPECS_INDEX.md`
> 日期：2026-12-02 · 版本 v1.1 · 状态：草稿
> 约束：仓颉代码经 `cangjie-coder`；AI 不运行 `cjpm build`；不改 `src/app/` 冻结区。

---

## 一、需求与存量功能关系分析

### 1.1 已实现功能（可直接复用）

| 需求功能 | 存量功能 | 代码位置 | 匹配度 |
|---|---|---|---|
| 执行 Python 脚本 | `python_execute` 工具 | `src/tool/python_executor_tool.cj:20-45`、`:72-79` | 部分（无会话/无锁） |
| 工具描述与分发 | `Tool` 接口与分发器 | `src/core/tool/tool.cj:12-57`、`src/tool/tool_dispatcher.cj` | 100% |
| 工具注册 | 内置工具注册表 | `src/tool/builtin_tools_registry.cj:10-28` | 100% |
| 长作业承载 | LRT 提交与产物 | `src/app/tools/long_running_task_tool.cj`、`LongRunningTaskArtifactDAO.cj` | 部分（需接作业状态） |
| 进程隔离 | L3 进程轨 | `src/app/services/lrt/lrt_plugin_client.cj` | 100% |
| 插件工程脚手架 | process 模板 | `src/plugin/tools/plugingen/templates/SKILL.process.md.tpl` | 100% |
| 权限 | 行级权限配置 | `src/app/core/PermissionConfig.cj:12-31` | 部分（需登记能力） |
| 审计 | 执行证据 | `src/interaction/execution_evidence_recorder.cj:11-60` | 部分 |

### 1.2 需要扩展的功能

| 需求功能 | 存量功能 | 扩展方向 | 复用度 |
|---|---|---|---|
| 持久内核 | `python_execute` | 由「一次性脚本」升级为「常驻会话 + 执行队列」 | 部分 |
| 数据读取 | 无 | 新增 CSV/Parquet/HDF5/NetCDF 适配器 | 新增为主 |
| 作业调度 | LRT | 增加 `backend=local/slurm` 的作业句柄与状态查询 | 部分 |
| 产物登记 | 产物 DAO | `artifact_type='artifact'/'data'` + `verification_result.kind='ai4s_figure'/'ai4s_data_profile'` | 部分 |

### 1.3 需要新增的功能

| 需求功能 | 为什么复用不成立 | 新增范围 |
|---|---|---|
| 内核会话 | `python_execute` 每次都是新进程，变量不保留，语义不可复用 | 会话服务 + 执行队列 |
| 依赖锁 | 既有工具无依赖求解与快照模型 | EnvLock 生成器 |
| 数据画像 | 运行时无任何结构化数据解析能力 | 四类格式适配器（分块） |
| 网络阻断 | 既有工具直接继承宿主网络 | 执行环境的网络策略钩子 |

### 1.4 复用结论

工具协议、进程隔离、产物表、权限与审计全部复用，复用率约 60%。核心新增集中在 `skills/compute-bridge/` 的 L3 插件与适配器；**宿主零代码改动**，工具由技能清单声明后自动装配。

---

### 1.5 原生数值内核复用判定（P2 暂缓）

| 候选 | 能力 | 是否进 `libs/` | 结论 |
|---|---|---|---|
| `Cangjie-TPC/scientific` | 线性代数、统计检验、FFT、ODE、无头绘图 | 否 | 以独立 CLI `science_native` 放入 `skills/compute-bridge/native/`，插件经 JSON 调用；宿主零链接改动 |
| Python 科学栈 | CSV/Parquet/HDF5/NetCDF、会话、调度 | 否（既有 skill 依赖） | 保持权威，负责数据 IO 与生态能力 |

复用不成立的部分：该库为 executable + `bin-dependencies`，依赖 OpenBLAS/LAPACKE/matplot++/gnuplot；直接进 `libs/` 会把原生工具链变成所有宿主构建者的强制前置条件，违反公共基础设施最小改动原则。详细论证见主工程 `research-scientific-lib.md`。

**启动条件（P2）**：P0/P1 全部 done 且资源允许；先完成主工程 AC1~AC8 与 AC10，再启动 POC；未达标前保持 `backend=python`，不写任何原生适配代码。

## 二、增量设计方案

### 2.1 实现模型

```
既有工具列表（技能声明自动装配，宿主零代码改动）
  ├─ science_kernel_*   → L3 插件 kernel_server
  ├─ science_data_inspect → L3 插件 data_service
  ├─ science_env_lock     → L3 插件 env_service
  ├─ science_plot_render  → L3 插件 plot_service
  └─ science_job_*        → L3 插件 job_service
          │ JSON-RPC over stdio
          ▼
skills/compute-bridge/
  ├─ kernel_server.py   会话池、队列、超时、崩溃重建
  ├─ data_service.py    四格式分块画像
  ├─ env_service.py     依赖解析 + 哈希
  ├─ plot_service.py    图像 + 结构化描述
  ├─ job_service.py     local/slurm 后端
  └─ net_guard/         执行环境网络钩子
```

### 2.2 接口设计

| 方法 | 请求 | 响应 | 错误 |
|---|---|---|---|
| `kernel.create` | `{language, requirementsRef?}` | `{sessionId, envLock}` | `-32010 runtime_missing` |
| `kernel.exec` | `{sessionId, code, timeoutMs?}` | `ExecResult` | `-32011 session_closed` / `-32012 timeout` / `-32013 env_lock_failed` |
| `kernel.close` | `{sessionId}` | `{closed:true}` | `-32014 session_not_found` |
| `data.inspect` | `{path, format}` | `DataProfile` | `-32015 path_not_allowed` / `-32016 unsupported_format` |
| `env.lock` | `{language, requirementsRef}` | `EnvLock` | `-32013` |
| `plot.render` | `PlotSpec` | `{artifact, spec}` | `-32017 empty_dataset` |
| `job.submit` | `JobSpec` | `JobHandle` | `-32018 backend_unavailable` / `-32019 resource_exceeded` |
| `job.status` | `{jobId}` | `{state, usage}` | `-32020 job_not_found` |

- 幂等：`kernel.exec` 不幂等（有状态），但响应必须回传递增 `seq`，重复 `seq` 直接返回上次结果，避免网络重试造成重复执行。
- `data.inspect` 与 `env.lock` 幂等，按 `(path, mtime, size)` 与 `(language, requirementsRef, envFingerprint)` 缓存 10 分钟。

### 2.3 数据模型

- **不新建表**：EnvLock、DataProfile 作为 JSON 返回，由 `experiment-ledger` 写入 Run 快照；图表产物写 `artifact_type='artifact'`、画像写 `artifact_type='data'`，`verification_result.kind` 分别为 `ai4s_figure` / `ai4s_data_profile`。
- 若画像产物需要独立检索（按数据集反查 Run），再评估在产物表增加索引，不新建表。

### 2.4 进度与可观测

- 日志：`session_id`、`kind`、`duration_ms`、`exit_code`、`memory_mb`、`backend`、`queue_wait_ms`。
- 指标：`sessions_active`、`exec_total`、`exec_fail_total`、`queue_depth`、`memory_peak_mb`、`network_blocked_total`。
- 长执行（>10 秒）通过宿主事件通道推送进度心跳。

### 2.5 人在回路

1. 管理员配置允许根目录、解释器路径、离线包目录与资源上限（闸口一）。
2. 首次使用 SLURM 后端须人工验证 `sbatch/squeue` 连通性并留存输出（闸口二）。
3. 数据涉敏时，由科研人员确认脱敏策略后再生成画像样例（闸口三）。

### 2.6 防回退约束

- 禁止：无 EnvLock 执行；执行成功后不返回 EnvLock。
- 判据：抽查任意执行结果，`envFingerprint` 存在且可复算。
- 禁止：路径越界读取；URL 直取远程数据。
- 判据：构造越界路径请求必须返回 `path_not_allowed`；代码中出现 `http://` 输入时一律拒绝。
- 禁止：后端不可用时静默降级。

---

### 2.7 原生数值内核集成设计（P2 暂缓）

- **目录**：`skills/compute-bridge/native/` 存放 `science_native` 可执行与启动脚本；`skills/compute-bridge/scripts/science_native_adapter.py` 负责 JSON 编解码、超时与降级。
- **协议**：一次调用一次进程，stdin 传 `{op, args, timeoutMs}`，stdout 返回 `ScienceNativeResult`；stderr 仅作诊断，不进入业务结果。
- **操作集**：`linalg.solve`、`stats.ttest`、`stats.describe`、`fft.forward`、`ode.solve`、`plot.line`（输出 PNG/SVG 到临时目录后登记为产物）。
- **后端选择**：技能参数 `backend=auto|python|science_native`；`auto` 优先原生，缺失/失败显式回退并标注。
- **交叉校验**：`scripts/native_parity_check.py` 固化 10 组基准（矩阵、ttest、FFT、ODE），CI 与首次启用时执行，阈值 1e-9。
- **打包**：原生依赖与 DLL 清单记录在 `native/MANIFEST.md`；断网安装脚本校验哈希；不修改宿主 `cjpm.toml` 与 PATH。

### 2.8 EnvLock 与演示数据基线

- **EnvLock schema**：`pythonVersion`、`packages[{name, version, source, sha256}]`、`wheelCachePath`、`platform`、`createdAt`；`envFingerprint = sha256(canonical(EnvLock))`。
- **复跑绑定**：Run 快照保存 `envFingerprint`；复跑先比对，不一致直接降级并标注，不静默继续。
- **演示数据基线**：固定一份公开数据集快照（CSV + Parquet 各一份），记录文件名、SHA256、行列数、文件大小、期望统计值与容差、离线包路径；AC5 只用该快照。
- **PlotSpec → GenUI 映射**：`line_chart` → 曲线卡；`table` → 对照表卡；`formula` → 公式卡；三卡与图片产物同源。

## 1. 设计概述

### 1.1 设计目标

让科研智能体在 10 秒内获得可用的、可锁定的计算会话，并在 60 秒内完成 1 GB 数据的结构画像与统计摘要。

### 1.2 设计原则

会话有状态、执行有锁、数据有画像、路径有白名单、后端显式。

### 1.3 技术选型

| 组件 | 技术选型 | 说明 |
|---|---|---|
| 宿主 | 仓颉 runtime | 工具与插件体系 |
| 插件服务 | Python | 科学栈生态成熟，进程隔离运行 |
| 数据格式 | pandas/pyarrow/h5py/xarray | 按需加载，分块读取 |
| 调度 | 本地进程 / SLURM | 可选后端 |

## 2. 系统架构

见 §2.1。会话服务持有解释器子进程；数据与绘图服务可复用同一会话或独立短进程。

## 3. 详细设计

### 3.1 会话服务

- 每会话一个 `subprocess.Popen`，stdin/stdout 通过带长度前缀的 JSON 协议通信。
- 执行队列串行化；`seq` 单调递增；结果落内存环形缓冲（最近 50 条）以支持重试回放。
- 崩溃检测：进程 `poll()` 非空即置 `crashed`，下次执行前重建。

### 3.2 依赖与网络

- 依赖解析优先读取离线目录清单；禁止公网索引。
- 网络钩子：执行前注入 `sitecustomize`，拦截 `socket.connect` 与 `urllib` 出站，命中即记录 `network_blocked` 并抛错。

### 3.3 数据画像

- CSV：分块读取，累计行数、缺失数、Welford 在线方差与分位草图。
- Parquet：按 row group 流式统计。
- HDF5/NetCDF：按数据集名称遍历，仅读取元数据与样本切片。

### 3.4 绘图

- 图像由 Matplotlib 无头后端生成；同时输出系列数据 JSON（x/y/标签），二者同源。

### 3.5 调度

- `local`：子进程执行，采集 `rusage`。
- `slurm`：生成作业脚本，`sbatch` 提交，`sacct` 查询；失败重试 3 次。

### 3.6 原生内核调用链（P2 暂缓）

1. 工具收到请求，读取 `backend` 与操作类型。
2. 适配器检查 `science_native` 存在性与版本指纹；不满足则直接走 Python 分支并标注。
3. 原生分支启动子进程（工作目录限定为任务临时目录），设置超时与网络阻断环境变量，写入 JSON 请求。
4. 读取 stdout，校验 JSON schema 与 `exitCode`；绘图产物移动到产物目录并计算哈希。
5. 若为首次启用或版本升级，执行 10 组交叉校验；未通过则把后端标记为不可用。
6. 返回 `ScienceNativeResult`，由 EL 写入 Run 快照（含 `backend`、`envFingerprint`、`numericCheck`）。

## 4. 数据设计

见 spec §6；全部 JSON 化，无新表。

## 5. API 设计

对外不新增 HTTP 路由；能力经插件方法与既有工具装配暴露，宿主零代码改动。若管理端需要查看会话，复用既有 LRT 任务详情页，不新增控制器。

## 6. 接口设计

- 内部：插件 ↔ 解释器子进程（长度前缀 JSON）。
- 外部：插件 ↔ 宿主（JSON-RPC over stdio），仅 SPECS_INDEX IF-02a~e。

## 7. 安全设计

路径白名单、网络阻断、资源上限、依赖来源白名单、全量审计、默认全拒权限 `science:exec`。

## 8. 性能设计

会话池上限 4；画像分块 64 MB；绘图采样上限 10000 点（超出降采样并标注）。

## 9. 部署设计

随包提供 `python-offline/`（wheel 目录）与校验和；安装脚本校验后创建虚拟环境；SLURM 可选配置。

### 9.1 原生内核部署（P2 暂缓）

- 随技能目录分发 `science_native` 与原生依赖清单，不进入宿主安装包。
- 演示机与信创环境分别验证 x86_64 与 ARM；未验证平台默认 `backend=python`。
- 断网环境预置 gnuplot 与字体资源（若 `save()` 依赖），并在启动自检中报告缺失项。

## 10. 附录

### 10.1 参考文档

主工程 `research.md`、`skills/uctoo-dev-manual/`、`specs/genui-chat-integration/spec.md`。

### 10.2 变更历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| 1.0 | 2026-12-01 | 主工程 | 初始版本 |
