# 任务规划：科学计算与数据互操作桥（compute-bridge）

> 关联需求：`specs/TEC-AGI-AI4S--compute-bridge/spec.md`
> 关联设计：`specs/TEC-AGI-AI4S--compute-bridge/design.md`
> 主工程账本：`specs/TEC-AGI-AI4S/SPECS_INDEX.md`
> 生成日期 / 版本 / 状态：2026-12-02 / v1.2 / 草稿
> 角色约定：`cangjie-coder` 仅负责插件骨架、Tool 描述与仓颉侧边界；`kernel_server`/`env_service`/`data_profile`/`plot_service`/`job_service` 按 `python-l3`；SKILL.md 按 `skill-author`；L1/L2 用例按 `tester`。

## 开发规范（全任务强制遵守）

- 仓颉侧改动一律经 `cangjie-coder`；Python 插件脚本按其技能目录规范组织。
- 先读 `skills/uctoo-dev-manual/` 对应章节；插件用 `plugingen`（process 轨）生成；新增 DDL 入 `sql/incremental/`；新增能力登记 `permissions` 与 `role_has_permission`。
- 边界：本子系统负责会话、依赖锁、数据画像、绘图、调度；**不碰** Run 编排（EL）、定理证明（LV）、写作与评审（RS）。
- AI 不运行 `cjpm build`；编译与联调由人工执行并回传。
- 对外仅暴露 IF-02a~e，新增方法先改 SPECS_INDEX §3。

## 任务总览

| 编号 | 任务 | 关联需求 | 关联设计 | 负责子 agent | 状态 | 预计产出 |
|---|---|---|---|---|---|---|
| T-CB-01 | 读取账本与底座规范 | 全部 | §一 | 主控 | [ ] | 阅读记录 |
| T-CB-02 | plugingen 生成 process 轨插件骨架 | — | §2.1 | cangjie-coder | [ ] | 插件工程 |
| T-CB-03 | 会话池与解释器拉起 | REQ-001 | §3.1 | cangjie-coder | [ ] | kernel_server |
| T-CB-04 | 带长度前缀的 JSON 协议与 seq | REQ-002 | §3.1 | cangjie-coder | [ ] | 协议层 |
| T-CB-05 | 执行队列、超时与崩溃重建 | REQ-002/003 | §3.1 | cangjie-coder | [ ] | 稳定性链路 |
| T-CB-06 | 依赖解析与 EnvLock | REQ-004/005 | §3.2 | cangjie-coder | [ ] | env_service |
| T-CB-07 | 离线包目录与内网镜像配置 | REQ-005 | §9 | 主控 | [ ] | 配置与清单 |
| T-CB-08 | 路径白名单校验 | REQ-007 | §7 | cangjie-coder | [ ] | 校验器 |
| T-CB-09 | CSV 分块画像 | REQ-006 | §3.3 | cangjie-coder | [ ] | csv 适配器 |
| T-CB-10 | Parquet 流式画像 | REQ-006 | §3.3 | cangjie-coder | [ ] | parquet 适配器 |
| T-CB-11 | HDF5/NetCDF 元数据画像 | REQ-006 | §3.3 | cangjie-coder | [ ] | 科学格式适配器 |
| T-CB-12 | 统计方法与缺失值声明 | REQ-009 | §3.3 | cangjie-coder | [ ] | 统计模块 |
| T-CB-13 | 绘图与结构化描述同源 | REQ-008 | §3.4 | cangjie-coder | [ ] | plot_service |
| T-CB-14 | 产物登记（图表/画像） | REQ-008 | §2.3 | cangjie-coder | [ ] | 产物链路 |
| T-CB-15 | 网络阻断钩子 | REQ-012 | §3.2 | cangjie-coder | [ ] | net_guard |
| T-CB-16 | local 调度与资源采集 | REQ-010/011 | §3.5 | cangjie-coder | [ ] | job_service |
| T-CB-17 | SLURM 提交与状态查询 | REQ-010/011 | §3.5 | 主控 | [ ] | slurm 适配器 |
| T-CB-18 | 技能工具声明与自动装配 | 全部 | §2.2 | cangjie-coder | [ ] | Tool 描述 |
| T-CB-19 | 权限登记 `science:exec` | REQ-012 | §7 | 主控 | [ ] | 权限记录 |
| T-CB-20 | 日志与指标 | REQ-012 | §2.4 | cangjie-coder | [ ] | 指标输出 |
| T-CB-21 | L1 单测：会话/画像/锁 | 全部 | §3 | 主控 | [ ] | 测试记录 |
| T-CB-22 | L2 冒烟：与 EL 联调 Run 快照 | REQ-004/006 | §2.3 | 主控 | [ ] | 联调报告 |
| T-CB-23 | 演示脚本（公开数据集） | 全部 | §2.5 | 主控 | [ ] | 演示步骤 |
| T-CB-24 | **P2** 原生内核 POC：cjc 1.1.3 编译 + 5 API 验证 | REQ-013 | §2.7 | 主控 | [ ] | POC 报告 |
| T-CB-25 | **P2** CLI JSON 协议与适配器 | REQ-013 | §2.7 | cangjie-coder | [ ] | `science_native_adapter` |
| T-CB-26 | **P2** 双栈权威分工与显式降级 | REQ-013/014 | §2.7 | cangjie-coder | [ ] | 后端路由 |
| T-CB-27 | **P2** 10 组基准交叉校验（≤1e-9） | REQ-014 | §2.7 | 主控 | [ ] | 校验报告 |
| T-CB-28 | **P2** 离线 DLL 清单与 ARM 验证 | REQ-013 | §9.1 | 主控 | [ ] | `native/MANIFEST.md` |

> **优先级说明（2026-12-02）**：T-CB-24~28 全部为 P2 暂缓事项，**不阻塞 MVP、不纳入一等奖基线**；P0/P1 完成且资源允许后再启动。

## 任务依赖关系图

```
T-CB-01 → T-CB-02 → T-CB-03 → T-CB-04 → T-CB-05
                    ├→ T-CB-06 → T-CB-07
                    ├→ T-CB-08 → T-CB-09/10/11 → T-CB-12 → T-CB-13 → T-CB-14
                    ├→ T-CB-15
                    └→ T-CB-16 → T-CB-17
T-CB-05 & T-CB-14 → T-CB-18 → T-CB-19 → T-CB-20
T-CB-20 → T-CB-21 → T-CB-22 → T-CB-23
T-CB-24 → T-CB-25 → T-CB-26 → T-CB-27 → T-CB-28（P2 可选，最后执行，不阻塞 L1/L2）
```

## 任务详细说明

### T-CB-01 读取账本与规范
- 目标：确认 IF-02a~e、AC5、以及本子系统不碰的边界。
- 步骤：读 `SPECS_INDEX` §2/§3/§5；读 `uctoo-dev-manual` 插件章节与权限章节。
- 验收：复述五条契约与「不碰 EL 的 Run 编排」边界。

### T-CB-02 插件骨架
- 目标：得到可安装的 process 轨插件与卸载脚本。
- 步骤：`plugingen --mode process` 生成；确认清单与入口；确认可卸载。
- 验收：安装后 `kernel.create` 以外的方法返回 `not_ready`，`descriptor` 正常。

### T-CB-03 会话池
- 目标：REQ-CB-001。
- 步骤：进程池上限 4；拉起时设置工作目录与资源限制；记录 PID 与启动耗时。
- 产出：`kernel_server.py` 会话管理段。
- 验收：冷启动 ≤10 秒；第 5 个会话返回排队位次。

### T-CB-04 协议层
- 目标：REQ-CB-002 的可靠通信。
- 步骤：长度前缀 JSON；请求/响应均带 `seq`；环形缓冲保存最近 50 条结果。
- 验收：重复发送同一 `seq` 返回上次结果，不触发重复执行。

### T-CB-05 队列与恢复
- 目标：REQ-CB-002/003。
- 步骤：串行队列；超时终止当次执行；`poll()` 检测崩溃并重建。
- 验收：超时后会话仍可用；kill -9 后下次执行返回 `session_crashed_restarted`。

### T-CB-06 EnvLock
- 目标：REQ-CB-004/005。
- 步骤：解析依赖；收集包版本；按名称排序；计算 SHA-256；失败即拒绝执行。
- 验收：改动一个包版本，哈希变化；依赖缺失返回 `dependency_missing`。

### T-CB-07 离线依赖
- 目标：AC8 离线可跑。
- 步骤：准备 wheel 目录与清单；配置内网镜像；写校验脚本。
- 验收：断网环境 `env.lock` 与执行均成功。

### T-CB-08 路径白名单
- 目标：REQ-CB-007。
- 步骤：配置允许根目录；规范化路径后比对前缀；拒绝 `..` 穿越与符号链接逃逸。
- 验收：越界路径返回 `path_not_allowed` 且无文件句柄打开。

### T-CB-09~11 数据画像
- 目标：REQ-CB-006。
- 步骤：CSV 分块 + Welford；Parquet 按 row group；HDF5/NetCDF 仅元数据与切片。
- 验收：1 GB CSV 画像 ≤60 秒，内存峰值 ≤1.5 倍文件大小；三格式各一组样例通过。

### T-CB-12 统计模块
- 目标：REQ-CB-009。
- 步骤：实现描述统计与常见检验；强制输出方法名、假设、缺失值策略；样本不足时报错。
- 验收：结果字段齐全；样本不足返回 `insufficient_sample`。

### T-CB-13 绘图
- 目标：REQ-CB-008。
- 步骤：无头后端出图；同时导出系列数据 JSON；超过 10000 点降采样并标注。
- 验收：抽样 3 点图像与 JSON 一致。

### T-CB-14 产物登记
- 目标：REQ-CB-008 的落库要求。
- 步骤：经宿主既有 CRUD API 写 `long_running_task_artifact`（`artifact_type='artifact'/'data'`，`verification_result.kind='ai4s_figure'/'ai4s_data_profile'`）；带内容哈希。
- 验收：查询产物表可据 Run 反查图表。

### T-CB-15 网络阻断
- 目标：REQ-CB-012。
- 步骤：注入 `sitecustomize` 拦截 socket/urllib；命中记录事件并抛错。
- 验收：执行 `requests.get("http://example.com")` 被阻断且审计有 `network_blocked`。

### T-CB-16 local 调度
- 目标：REQ-CB-010/011。
- 步骤：子进程执行、资源上限校验、`rusage` 采集、状态查询。
- 验收：超限返回 `resource_exceeded`；未知作业 ID 返回 `job_not_found`。

### T-CB-17 SLURM 适配
- 目标：REQ-CB-010/011。
- 步骤：生成作业脚本；`sbatch` 提交；`sacct` 查询；失败重试 3 次。
- 验收：集群不可达返回 `backend_unavailable`，不降级。

### T-CB-18~20 工具装配、权限、指标
- 目标：让 LLM 可见工具、越权被拒、指标可查；工具在技能清单中声明，**宿主零代码改动**。
- 验收：模型可调用 `science_data_inspect`；无权限 403；指标数值与操作次数一致。

### T-CB-21~23 测试、联调、演示
- 目标：L1 覆盖会话/画像/锁；L2 与 EL 跑通 Run 快照；演示用固定公开数据集。
- 验收：AC5 通过；L2 冒烟用例 1 通过；演示脚本 3 分钟内完成「读数据→画像→统计→出图」。
- 数据验收附件：固定 CSV + Parquet 快照，记录文件名、SHA256、行列数、文件大小、期望统计值、容差与离线包路径；AC5 只使用该快照，现场不临时找数据。

## 需求覆盖追踪矩阵

| 需求 | 覆盖任务 | 状态 | 备注 |
|---|---|---|---|
| REQ-CB-001 | T-CB-03 | 全覆盖 | 会话池 |
| REQ-CB-002 | T-CB-04/05 | 全覆盖 | 状态保持 |
| REQ-CB-003 | T-CB-05 | 全覆盖 | 超时 |
| REQ-CB-004 | T-CB-06 | 全覆盖 | EnvLock |
| REQ-CB-005 | T-CB-06/07 | 全覆盖 | 离线依赖 |
| REQ-CB-006 | T-CB-09/10/11 | 全覆盖 | 四格式 |
| REQ-CB-007 | T-CB-08 | 全覆盖 | 白名单 |
| REQ-CB-008 | T-CB-13/14 | 全覆盖 | 图数一致 + 登记 |
| REQ-CB-009 | T-CB-12 | 全覆盖 | 方法与缺失值 |
| REQ-CB-010 | T-CB-16/17 | 全覆盖 | 双后端 |
| REQ-CB-011 | T-CB-16/17 | 全覆盖 | 不静默降级 |
| REQ-CB-012 | T-CB-15/19/20 | 全覆盖 | 网络+权限+审计 |
| REQ-CB-013 | T-CB-24/25/26/28 | 全覆盖 | 独立进程 + 零链接 + 离线 |
| REQ-CB-014 | T-CB-26/27 | 全覆盖 | 权威分工 + 交叉校验 |

## 验收检查清单（终验）

- [ ] spec 全部 REQ 有实现且验收条件通过
- [ ] DFX：冷启动 10 秒、画像 60 秒、并发 4、内存上限实测
- [ ] 复用项未被重写（Tool/进程轨/产物 DAO 均为调用）
- [ ] 编译/类型检查/lint 通过（人工确认）
- [ ] spec/design/tasks 与实现一致
- [ ] L2 冒烟：EL 的 Run 快照包含 `env_lock` 与 `data_profile`
- [ ] 宿主 `cjpm.toml`/PATH 无原生库改动，`git status src/` 无新增（P2 启动后同样适用）
- [ ] P2 可选：原生内核断网可跑；交叉校验 10/10 且最大相对误差 ≤1e-9（不计入 MVP 验收）

## 修订记录

| 日期 | 轮次 | 触发来源 | 改动文件 | 验证结果 |
|---|---|---|---|---|
| 2026-12-01 | 1 | 主工程拆分 | spec/design/tasks 初稿 | 待闸口 confirm |
| 2026-12-02 | 2 | 前置调研 confirm（scientific 库 + 技能生态） | spec v1.1（新增 REQ-013/014 与 §5.6）、design v1.1（§1.5/§2.7/§3.6/§9.1）、tasks v1.1（T-CB-24~28） | 待闸口 confirm；原生内核 POC 需人工编译 |
| 2026-12-02 | 3 | 用户决定 scientific 库降为低优先级 | spec/design/tasks v1.2：REQ-013/014 与 T-CB-24~28 标记 P2 暂缓，不纳入 MVP | 当前不启动 POC |
| 2026-12-02 | 4 | 第二轮独立评审 | 按 R2 修订：产物落库改 artifact_type/kind、EnvLock 与数据基线、PlotSpec 映射、角色映射、P2 隔离 | 契约校验通过；待人工 confirm |
