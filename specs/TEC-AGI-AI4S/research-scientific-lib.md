# 技术选型调研：仓颉 Scientific 科学计算库是否集成进 `libs/`

> 阶段：research（主工程增补）
> 主工程：`specs/TEC-AGI-AI4S/`
> 关联子系统：`specs/TEC-AGI-AI4S--compute-bridge/`
> 日期：2026-12-02 · 版本 v1.1 · 状态：已 confirm（2026-12-02）· 优先级：**P2（暂缓，最后考虑）**
> 调研对象：`D:\UCT\products\atomgit\scientific`（本地 clone）

---

## 1. 调研问题

`compute-bridge` 当前设计以 Python 科学栈（pandas/pyarrow/h5py/xarray/matplotlib）实现科学计算。仓颉开源社区存在原生科学计算库 `Cangjie-TPC/scientific`。需要判断：

1. 是否有必要把它集成到 `apps/agentskills-runtime/libs/` 供科学计算使用；
2. 若有必要，应以什么形态集成，才不破坏「技能插件优先、宿主只做公共基础设施」的交付红线。

## 2. 调研对象与事实

| 项 | 事实 | 证据 |
|---|---|---|
| 来源 | atomgit `Cangjie-TPC/scientific` | `git remote -v` |
| 最新提交 | `3cd93305`，2025-12-06，`Improve readme` | `git log -1` |
| 许可 | Apache-2.0 | `license.md` |
| 代码规模 | `src/` 约 30,777 行仓颉代码 | 行数统计 |
| 版本/编译器 | `version=0.1.0`、`cjc-version=1.0.0`（changelog 标注 1.0 发布于 2025-09-12） | `cjpm.toml`、`changelog.md` |
| 交付形态 | `output-type=executable`，通过 `bin-dependencies.path-option` 被消费，**不是**可直接 `[dependencies]` 引用的源码包 | `cjpm.toml`、`module.json`、README |
| 原生依赖 | OpenBLAS、LAPACKE、matplot++(`cjmat`)、cdflib、besselj、asa111、mt19937、pocketfft、utils | `compile-option`、README |
| 模块 | `linear`（LAPACK/CBLAS）、`stats`（80+ 分布 + ttest/kstest/ranktest/f_oneway/linregress/pearson/spearman/kendalltau）、`fft`、`ode`（Runge-Kutta）、`special`、`numbers`（Real/Float/Complex）、`matplot`（55 类图，`save(path, "png"/"svg")`） | 源码目录 |
| Windows 构建 | 需 MSYS2/MinGW-w64、gfortran、cmake；README 明确要求把 `C:\msys64\mingw64\bin` 置于 PATH **首位**，并额外加入 `src/thirdParty/solib` | README「构建指南（Windows）」 |
| 第三方源码体积 | `src/thirdParty` 源码约 0.6 MB；**编译产物（solib）未随仓库分发**，需 `make all` / `run_win.sh` 生成 | 目录核查 |
| 测试 | `tests/` 内含各图表的 PNG/SVG 金样，`src/**/demo.cj` 可作 API 用例 | 目录核查 |
| 参考文章 | 微信文章因反爬返回空内容，未能获取；本调研以本地源码与 README 为准 | WebFetch 结果为空 |

结论先行：该库在「线性代数 / 统计检验 / FFT / ODE / 原生绘图」上是**真实可用的成熟实现**，但**不覆盖数据文件 IO、会话、依赖锁、调度与产物登记**。

## 3. 能力对照（对照 `compute-bridge/spec.md`）

| compute-bridge 需求 | scientific 库 | 判定 |
|---|---|---|
| 统计检验与描述统计 | ttest、kstest、ranktest、f_oneway、linregress、pearson/spearman/kendalltau、80+ 分布 | 可替代 Python |
| 线性代数 / 矩阵 / FFT / ODE | LAPACK/CBLAS、pocketfft、Runge-Kutta | 可替代 |
| 绘图产物（PNG/SVG） | `matplot.save()`，55 类图 | 基本可替代（gnuplot 依赖待实测） |
| CSV / Parquet / HDF5 / NetCDF 读取 | 无 | 不可替代 |
| 内核会话（变量保持、崩溃重建） | 无 | 不可替代 |
| 依赖锁 EnvLock | 无 | 不可替代 |
| 本地 / SLURM 调度、产物登记 | 无 | 不可替代 |

因此它是「数值内核」，不是「计算桥」的替代品；Python 仍须承担数据 IO、会话、调度与产物链路。

## 4. 集成路线比较

| 路线 | 做法 | 优点 | 代价与风险 | 结论 |
|---|---|---|---|---|
| **A 独立 CLI / 进程（推荐）** | 编译为独立可执行，置于 `skills/compute-bridge/native/`，由插件以 JSON 进出调用；或封装为 L3 子进程 | 宿主零代码、零链接参数改动；可独立装卸回滚；符合交付形态红线；可先做 POC | 多一次进程启动开销；需自定义 JSON 协议 | **采纳** |
| B 源码进 `libs/scientific` | 改 `output-type=static`，加入 `[dependencies]`，在宿主 `cjpm.toml` 增加 8 个原生库链接参数 | 同进程调用最直接，仓颉原生叙事最强 | 所有宿主构建者被迫安装 MSYS2/gfortran/OpenBLAS；Windows DLL 搜索顺序易冲突；`cjc 1.0.0→1.1.3` 需重编验证；安装包显著增大；改动宿主构建契约 | **暂不采纳**，作为 P2 候选 |
| C 维持纯 Python 科学栈 | 现有 CB 设计不变 | 零成本、生态最全 | 弱化「采用仓颉语言」的参赛技术叙事 | 作为兜底保留 |

关键判据：`libs/` 现有依赖（yaml4cj、pgsql-driver、json4cj 等）全部为**纯仓颉 path 依赖**，没有任何「带原生库链接参数」的先例。把 scientific 直接放入 `libs/` 会把原生工具链变成所有使用者的强制前置条件，违反公共基础设施的最小改动原则。

## 5. 决策

> **优先级调整（2026-12-02）**：用户决定将该库集成降为 **P2（最后考虑）**。当前**不启动 POC、不改任何文档契约**；先完成 Lean 验证、实验证据链与科研技能治理等 P0/P1 事项，资源允许时再回到本节。

1. **保留路线 A 作为 P2 备选**：未来若启动，以独立 CLI/进程形态接入 `compute-bridge`，命名为 `science_native`，仅承担线性代数、统计检验、FFT、ODE、无头绘图。
2. **暂不修改 `libs/` 与宿主 `cjpm.toml`**；宿主代码改动预算维持 0。
3. **升级进 `libs/` 的触发条件**（须全部满足）：
   - POC 全绿且已稳定运行 ≥1 个迭代；
   - 被 ≥2 个子系统（如 CB 与 EL 的复跑校验）同进程依赖；
   - 离线打包体积与 DLL 依赖可控，且在目标演示机与信创环境验证通过；
   - 经主工程闸口确认，并在 `SPECS_INDEX` §6 登记为公共基础设施变更。
4. **双栈一致性规则**：每类运算只设一个权威实现——
   - 权威 = `science_native`：线性代数、统计检验、FFT、ODE、PNG/SVG 绘图；
   - 权威 = Python：CSV/Parquet/HDF5/NetCDF 读取、会话状态、调度、产物登记；
   - 交叉校验：抽取 10 组基准，`science_native` 与 numpy/scipy 结果相对误差 ≤1e-9，超出即阻断发布。

## 6. 门槛与风险

### 6.1 必须通过的六道门槛

1. **编译器兼容**：用 cjc 1.1.3 从源码重编译；现有 1.0.0 产物不保证 ABI 兼容。
2. **原生打包**：确认 Windows x64 离线 DLL 集合与总体积，验证 PATH 首位设置不影响宿主既有依赖。
3. **无头出图**：`save(png/svg)` 是否仍需 gnuplot 进程；若需要，纳入离线安装清单。
4. **跨平台**：验证 Linux x86_64 与信创 ARM（鲲鹏）可用性；README 仅给出 `x86_64-unknown-linux-gnu` 示例。
5. **许可合规**：Apache-2.0 之外，需为 OpenBLAS、gnuplot、matplot++ 等捆绑组件补 NOTICE 与再分发说明。
6. **数值一致性**：与 numpy/scipy 的 10 组基准交叉校验通过。

### 6.2 风险登记

| 风险 | 影响 | 缓解 |
|---|---|---|
| 原生 DLL 与宿主 DLL 冲突 | 启动失败或功能异常 | 独立进程隔离；不把 MinGW `bin` 注入宿主 PATH |
| 包体显著增大 | 离线安装包与演示机部署成本上升 | 只打包用到的库；POC 阶段实测体积后再决策 |
| 双栈结果不一致 | 同一结论两处算出不同数值 | 单一权威实现 + CI 交叉校验 |
| 库版本与 API 稳定性（v0.1.0/changelog 1.0） | 升级可能破坏接口 | 固定 commit；本地 vendored；不跟随时升级 |
| 绘图依赖桌面/gnuplot | 服务器无头环境出图失败 | 优先 PNG/SVG 文件输出；POC 验证无头模式 |

## 7. POC 计划与验收判据（P2 阶段执行，当前不启动）

| 步骤 | 内容 | 通过判据 |
|---|---|---|
| P0-1 | 独立目录用 cjc 1.1.3 编译（人工在独立 cmd 环境执行并回传） | 生成可执行文件，无链接错误 |
| P0-2 | 跑通 5 个 API：矩阵乘、`ttest`、FFT、ODE、`save("x.png","png")` | 5/5 成功，图像可打开 |
| P0-3 | 断网复跑 P0-2 | 全部成功（gnuplot 若必需则已离线预置） |
| P0-4 | 与 numpy/scipy 对齐 10 组结果 | 相对误差 ≤1e-9（绘图不比数值） |
| P1-1 | 定义 CLI JSON 协议：`linalg.solve`/`stats.ttest`/`fft.forward`/`ode.solve`/`plot.line` | 入参出参 schema 固定，可被插件调用 |
| P1-2 | 接入 `compute-bridge` 作为**可选**后端，Python 后端保留 | 切换后端不改变上层接口 |
| P2 | 评估是否升级进 `libs/` | 满足 §5 第 3 条全部条件 |

## 8. 对既有 SDD 文档的影响

- **当前不改契约**：POC 通过前，`SPECS_INDEX` §3 不新增接口，`compute-bridge` 的 IF-02a~e 保持不变。
- POC 通过后需增补（届时单独走 spec 修订）：
  1. `compute-bridge/spec.md` 增加「原生数值内核可选后端」需求（建议编号 `REQ-CB-013`）；
  2. `compute-bridge/design.md` 增加 `native/` 目录与 CLI 协议、双栈权威划分；
  3. `SPECS_INDEX` §2 备注与 §7 风险表更新；
  4. 如升级进 `libs/`，在 §6 登记为公共基础设施变更。
- 本文结论不改变主工程「宿主代码改动预算 = 0」的红线。

## 9. 资料来源

1. 本地仓库 `D:\UCT\products\atomgit\scientific`：`README_CN.md`、`cjpm.toml`、`module.json`、`changelog.md`、`license.md`、`src/**`、`tests/**`。
2. `git log -1` / `git remote -v`（提交 `3cd93305`，2025-12-06）。
3. 参考文章 `https://mp.weixin.qq.com/s/xksJTfpRzNpUTw8z6ScjuQ`（反爬导致内容为空，未采用其表述）。
4. 主工程 `research.md` §4、`compute-bridge/spec.md`、`SPECS_INDEX.md`。

## 10. 修订记录

| 日期 | 版本 | 触发来源 | 改动摘要 | 结论 |
|---|---|---|---|---|
| 2026-12-02 | v1.0 | 用户提供本地 scientific 仓库与参考文章 | 完成事实核查、能力对照、路线比较、门槛与 POC 计划 | 采纳独立进程集成，暂不进 `libs/` |
| 2026-12-02 | v1.1 | 用户决定降为低优先级 | 优先级改为 P2 暂缓；明确当前不启动 POC、不改契约，P0/P1 完成后再评估 | P2 备选，最后考虑 |
