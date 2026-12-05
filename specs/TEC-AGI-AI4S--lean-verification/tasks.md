# 任务规划：Lean 形式化验证插件（lean-verification）

> 关联需求：`specs/TEC-AGI-AI4S--lean-verification/spec.md`
> 关联设计：`specs/TEC-AGI-AI4S--lean-verification/design.md`
> 主工程账本：`specs/TEC-AGI-AI4S/SPECS_INDEX.md`
> 生成日期 / 版本 / 状态：2026-12-01 / v1.0 / 草稿
> 角色约定：`cangjie-coder` 仅负责插件骨架、仓颉侧接口/配置与边界；服务端实现按 `python-l3`；技能文档按 `skill-author`；L1/L2 用例按 `tester`。表中旧的 `cangjie-coder` 标注以本约定为准。

## 开发规范（全任务强制遵守）

- **语言绑定**：仓颉 → `cangjie-coder`；前端 → `web-coder`；Python 插件脚本按 L3 模板既有风格编写，并纳入 `skills/lean-verification/scripts/`。
- **底座规范**：先读 `skills/uctoo-dev-manual/`，接口/表/权限分别对照 `docs/uctoo-v4/uctoo-v4-api-specification.md`、`uctoo-database-design-specification.md`、`user-permission-system.md`。
- **脚手架**：插件骨架用 `plugingen`（默认 process 轨）；新表/列 DDL 入 `sql/incremental/`；本子系统**不新增宿主路由**，若确需新增（仅限公共基础设施）必须登记 `permissions` 与 `role_has_permission`。
- **边界**：本子系统负责 Lean 语义、模板、证明执行与产物结构；**不碰** `compute-bridge` 的数据读取、`experiment-ledger` 的 Run 编排、`research-skills` 的评审逻辑。
- **编译**：AI 不运行 `cjpm build`，由人工在独立 cmd 环境编译并回传结果。
- **契约**：对外仅暴露 SPECS_INDEX §3 的 IF-01a~d，新增方法须先改契约。

## 任务总览

| 编号 | 任务 | 关联需求 | 关联设计 | 负责子 agent | 状态 | 预计产出 |
|---|---|---|---|---|---|---|
| T-LV-01 | L3 工具透传核实与闸口证据 | 全部 | §一 | 主控 | [ ] | `l3-tool-passthrough-evidence.md` |
| T-LV-02 | plugingen 生成 process 轨插件骨架 | — | §2.1 | cangjie-coder | [ ] | 插件工程目录 |
| T-LV-03 | `verifier.descriptor` 与工具链探测 | REQ-001 | §2.2 | cangjie-coder | [ ] | 就绪状态 |
| T-LV-04 | 六类模板 JSON 定义 | REQ-004 | §3.2 | 主控 | [ ] | `templates/*.json` |
| T-LV-05 | 模板加载与 schema 校验 | REQ-004/006 | §3.2 | cangjie-coder | [ ] | 模板注册表 |
| T-LV-06 | 模板渲染与字符白名单 | REQ-006/012 | §3.2 | cangjie-coder | [ ] | renderer |
| T-LV-07 | Lean 编译/证明执行与超时 | REQ-007/008 | §3.3 | cangjie-coder | [ ] | lean_runner |
| T-LV-08 | 并发闸门与排队位次 | REQ-009 | §2.2/§8 | cangjie-coder | [ ] | 限流器 |
| T-LV-09 | 证明缓存（哈希+版本） | REQ-010 | §2.2/§8 | cangjie-coder | [ ] | 缓存层 |
| T-LV-10 | ProofArtifact 组装与字段校验 | REQ-010 | §2.3 | cangjie-coder | [ ] | 产物结构 |
| T-LV-11 | 插件工具声明与自动装配 `lean_verify`/`lean_templates` | REQ-004/007 | §2.1 | cangjie-coder | [ ] | Tool 描述（前置：T-LV-01 结论为支持或已登记兜底） |
| T-LV-12 | 产物落 `long_running_task_artifact` | REQ-010 | §2.3 | cangjie-coder | [ ] | 落库链路 |
| T-LV-13 | 审计日志与健康指标 | REQ-012 | §2.4 | cangjie-coder | [ ] | 指标输出 |
| T-LV-14 | 权限登记 `lean:verify` | REQ-012 | §7 | 主控 | [ ] | permissions 记录 |
| T-LV-15 | 降级路径与报告声明 | REQ-011 | §2.5 | cangjie-coder | [ ] | 降级状态 |
| T-LV-16 | 离线安装包与校验脚本 | REQ-001 | §9 | 主控 | [ ] | `lean-offline/` |
| T-LV-17 | L1 单测：六模板正反例 | 全部 | §10 | 主控 | [ ] | 测试记录 |
| T-LV-18 | L2 冒烟：与 EL 证据页联调 | REQ-010/011 | §2.1 | 主控 | [ ] | 联调报告 |
| T-LV-19 | 现场演示脚本片段 | 全部 | §2.5 | 主控 | [ ] | 演示步骤 |
| T-LV-20 | SKILL.md 与文档收口 | 全部 | §10 | 主控 | [ ] | 交付文档 |

## 任务依赖关系图

```
T-LV-01 → T-LV-02 → T-LV-03
                     ├→ T-LV-04 → T-LV-05 → T-LV-06 → T-LV-07
                     │                                ├→ T-LV-08
                     │                                └→ T-LV-09
                     └→ T-LV-10 → T-LV-11 → T-LV-12
T-LV-07 → T-LV-13 → T-LV-14 → T-LV-15 → T-LV-16
T-LV-12 & T-LV-15 → T-LV-17 → T-LV-18 → T-LV-19 → T-LV-20
```

## 任务详细说明

### T-LV-01 L3 工具透传核实与闸口证据
- 目标：确认 `lean_verify` / `lean_templates` 能否经既有插件工具桥装配给 Agent，形成可复核结论。
- 步骤：读 `src/plugin/plugin_agent_tools.cj`、`src/plugin/external_plugin_route_gateway.cj`、`src/plugin/plugin_route_scanner.cj`；构造最小调用链（声明 → 注册 → 对话可见 → 调用 → 返回）；逐项记录文件与行号。
- 产出：`l3-tool-passthrough-evidence.md`，必须含「支持/不支持」结论、证据文件与行号、最小调用链、若不支持则给出 REST 兜底与 §6 登记建议。
- 验收：证据文件存在且四要素齐全；T-LV-11 仅在该结论为「支持」或「已登记兜底」后开始。

### T-LV-02 生成插件骨架
- 目标：得到可安装的 process 轨插件空壳。
- 步骤：`plugingen` 以 `--mode process` 生成；确认 `plugins.yaml` 清单与入口脚本；确认卸载脚本可回滚。
- 产出：`skills/lean-verification/` 目录骨架。
- 验收：安装后 `verifier.descriptor` 返回 `ready=false, toolchain="none"`。

### T-LV-03 工具链探测
- 目标：REQ-LV-001。
- 步骤：按白名单路径探测 `lean --version`；解析主次修订；写状态；5 分钟结果缓存。
- 产出：探测函数与状态字段。
- 验收：卸载工具链后状态变为 `toolchain_missing`，恢复后变回 `toolchain_ready`。

### T-LV-04 六类模板定义
- 目标：REQ-LV-004 的模板供给。
- 步骤：为 num/unit/bound/conserv/mono/error 各写一个模板 JSON；每个含 paramsSchema、claimPattern、exampleSource。
- 产出：`templates/*.json` 六个文件。
- 验收：六个 `exampleSource` 均可在离线工具链编译通过。

### T-LV-05 模板加载与校验
- 目标：REQ-LV-004/006。
- 步骤：启动时扫描目录；校验必填字段与类型；非法模板跳过并计数。
- 产出：模板注册表与 `template_load_errors` 指标。
- 验收：注入一个损坏 JSON，其余模板仍可用。

### T-LV-06 渲染与白名单
- 目标：REQ-LV-006/012。
- 步骤：占位符替换；校验长度 1~20000；拒绝 `import`、`open`、`IO.`、`unsafe` 片段。
- 产出：renderer 模块。
- 验收：含禁用片段的请求返回 `invalid_input`，不进入 Lean。

### T-LV-07 编译与证明执行
- 目标：REQ-LV-007/008。
- 步骤：先 `lean --check`，再执行证明；两段计时；超时杀进程组；采集 stdout/stderr。
- 产出：lean_runner 模块。
- 验收：构造死循环证明，121 秒内返回 `timeout` 且无僵尸进程。

### T-LV-08 并发闸门
- 目标：REQ-LV-009。
- 步骤：信号量上限 2；队列记录到达时间；排队超 60 秒转 `timeout`。
- 产出：限流器。
- 验收：并发 4 个请求，2 个立即执行、2 个返回位次。

### T-LV-09 缓存
- 目标：REQ-LV-010 的性能与幂等。
- 步骤：键 = `theoremHash + leanVersion + mathlibVersion + templateVersion`；TTL 24 小时；命中回显原产物。
- 产出：缓存模块与 `cache_hit_rate`。
- 验收：同一定理连发两次，第二次 `cacheHit=true` 且耗时 < 100 毫秒。

### T-LV-10 产物组装
- 目标：REQ-LV-010。
- 步骤：按 spec §6.3 校验必填字段；stdout 截断首尾各 64 KB；计算 contentHash。
- 产出：`ProofArtifact` 构造函数。
- 验收：缺 `contentHash` 的产物被拒绝落库。

### T-LV-11 插件工具声明与自动装配
- 目标：让 LLM 看见 `lean_verify` 与 `lean_templates`，且**不新增宿主代码**。
- 步骤：在插件清单与 `SKILL.md` 声明两个工具；描述中写清参数与返回状态枚举；由既有工具桥自动装配；若桥接能力不足，先按「宿主公共基础设施扩展」登记再动宿主。
- 产出：Tool 描述。
- 验收：模型可在对话中选中 `lean_verify` 并成功调用。

### T-LV-12 产物落库
- 目标：REQ-LV-010。
- 步骤：通过宿主**既有 CRUD API** 写 `long_running_task_artifact`（`artifact_type='proof'`，`verification_result.kind='ai4s_proof'`），不改 DAO 代码；失败时回传 `artifact_persist_failed`。
- 产出：落库链路。
- 验收：查询 Run 证明历史返回至少一条记录。

### T-LV-13 日志与指标
- 目标：REQ-LV-012。
- 步骤：输出 7 个结构化字段与 6 个指标；接入宿主日志通道。
- 产出：指标暴露。
- 验收：一次成功 + 一次失败后指标数值正确。

### T-LV-14 权限登记
- 目标：REQ-LV-012。
- 步骤：在 `permissions` 与 `role_has_permission` 登记 `lean:verify`；默认仅管理员与科研角色可用。
- 产出：SQL 与权限记录。
- 验收：无权限账号调用返回 403 且审计留痕。

### T-LV-15 降级路径
- 目标：REQ-LV-011。
- 步骤：`toolchain_missing` / `artifact_persist_failed` 时置 Run `degraded`；证据页与报告首页输出未验证声明。
- 产出：降级状态与文案。
- 验收：缺失工具链演示时报告首页出现「未验证」且无证明徽标。

### T-LV-16 离线安装包
- 目标：AC8 离线可跑。
- 步骤：打包 Lean 与 mathlib 指定版本、二进制 SHA256、离线目录结构；安装脚本执行解压、校验、写路径配置。
- 产出：`lean-offline/` 与安装脚本。
- 验收：断网机器上从离线包安装并跑通一个模板；缺包时返回 `toolchain_missing`，Run 标 `degraded`，不伪造通过。

### T-LV-17~T-LV-20 测试、联调、演示与收口
- 目标：L1 六模板正反例各一；L2 与 EL 证据页联调；演示脚本；文档收口。
- 验收：AC3/AC4 通过；L2 冒烟用例 2 通过；SKILL.md 与实际方法一致。
- 验收（反玩具定理）：每个演示模板必须绑定真实科研对象（数据列/拟合参数、单位换算、误差上界、边界约束），报告展示「定理—数据—结论」三联，否则不计入 AC3。

## 需求覆盖追踪矩阵

| 需求 | 覆盖任务 | 状态 | 备注 |
|---|---|---|---|
| REQ-LV-001 | T-LV-03/16 | 全覆盖 | 离线安装归 T-LV-16 |
| REQ-LV-002 | T-LV-03 | 全覆盖 | 未就绪直接拒绝 |
| REQ-LV-003 | T-LV-02 | 全覆盖 | 卸载脚本 |
| REQ-LV-004 | T-LV-04/05/11 | 全覆盖 | schema 校验 |
| REQ-LV-005 | T-LV-05 | 全覆盖 | 缺省稳定版 |
| REQ-LV-006 | T-LV-05/06 | 全覆盖 | 编译前拒绝 |
| REQ-LV-007 | T-LV-07 | 全覆盖 | 状态机 |
| REQ-LV-008 | T-LV-07 | 全覆盖 | 超时强杀 |
| REQ-LV-009 | T-LV-08 | 全覆盖 | 并发 2 |
| REQ-LV-010 | T-LV-09/10/12/18 | 全覆盖 | 缓存+落库+联调 |
| REQ-LV-011 | T-LV-15 | 全覆盖 | 降级声明 |
| REQ-LV-012 | T-LV-06/13/14 | 全覆盖 | 白名单+审计+权限 |

## 验收检查清单（终验）

- [ ] spec 全部 REQ 有实现且验收条件通过
- [ ] DFX：120 秒超时、并发 2、冷启动 15 秒、产物 ≤2 MB 均实测
- [ ] 复用项未被重新实现（进程轨、清单解析、产物 DAO 均为调用）
- [ ] 编译/类型检查/lint 通过（人工确认）
- [ ] spec/design/tasks 与实现一致，无漂移
- [ ] L2 冒烟：EL 证据页可见定理/状态/耗时；缺失工具链降级正确

## 修订记录

| 日期 | 轮次 | 触发来源 | 改动文件 | 验证结果 |
|---|---|---|---|---|
| 2026-12-01 | 1 | 主工程拆分 | spec/design/tasks 初稿 | 待闸口 confirm |
| 2026-12-02 | 2 | 第二轮独立评审 | 按 R2 修订：T-LV-01 改为透传核实硬闸、缓存键补 mathlibVersion、产物落库改 artifact_type/kind、doc-helper 口径收敛、反玩具定理与离线验收 | 契约校验通过；待人工 confirm |
