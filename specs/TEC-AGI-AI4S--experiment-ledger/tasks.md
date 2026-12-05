# 任务规划：实验可复现证据链（experiment-ledger）

> 关联需求：`specs/TEC-AGI-AI4S--experiment-ledger/spec.md`
> 关联设计：`specs/TEC-AGI-AI4S--experiment-ledger/design.md`
> 主工程账本：`specs/TEC-AGI-AI4S/SPECS_INDEX.md`
> 生成日期 / 版本 / 状态：2026-12-01 / v1.0 / 草稿
> 角色约定：`cangjie-coder` 仅负责插件骨架、仓颉侧接口与边界；编排/渲染服务端按 `python-l3`；报告模板与技能文档按 `skill-author`；GenUI 按 `web-coder`；L1/L2 用例按 `tester`。

## 开发规范（全任务强制遵守）

- 仓颉 → `cangjie-coder`；插件用 `plugingen`（process 轨）；接口遵循 `docs/uctoo-v4/uctoo-v4-api-specification.md`。
- 新增能力登记 `permissions` + `role_has_permission`；DDL 若有则入 `sql/incremental/`；**优先不新建表**。
- 边界：本子系统负责 Run 编排、复跑、差异、导出、权限判定；**不碰**执行实现（CB）、证明实现（LV）、技能内容（RS）。
- AI 不运行 `cjpm build`；编译与联调由人工执行并回传。
- 对外仅暴露 IF-03a~e。

## 任务总览

| 编号 | 任务 | 关联需求 | 关联设计 | 负责子 agent | 状态 | 预计产出 |
|---|---|---|---|---|---|---|
| T-EL-01 | 读取账本、API 规范与插件路由机制 | 全部 | §一 | 主控 | [ ] | 阅读记录 |
| T-EL-02 | plugingen 生成 process 轨插件与路由骨架 | — | §2.1 | cangjie-coder | [ ] | 插件工程 |
| T-EL-03 | Run 快照 schema 与 `runFingerprint` | REQ-001 | §3.1 | cangjie-coder | [ ] | 快照模型 |
| T-EL-04 | 五要素校验与拒绝清单 | REQ-003 | §3.1 | cangjie-coder | [ ] | 校验器 |
| T-EL-05 | Run 创建接口与幂等键 | REQ-001 | §2.2 | cangjie-coder | [ ] | `POST /runs` |
| T-EL-06 | 状态机与不可变约束 | REQ-002 | §3.1 | cangjie-coder | [ ] | 状态机 |
| T-EL-07 | 查询接口与分页 | REQ-012 | §2.2 | cangjie-coder | [ ] | `GET /runs` |
| T-EL-08 | 复跑编排（校环境→执行→复验） | REQ-004/006 | §3.2 | cangjie-coder | [ ] | replay_service |
| T-EL-09 | 一致性判定（数值容差+结构） | REQ-005 | §3.2 | cangjie-coder | [ ] | 判定器 |
| T-EL-10 | 复跑接口与幂等 | REQ-004 | §2.2 | cangjie-coder | [ ] | `POST /replay` |
| T-EL-11 | 五维差异引擎 | REQ-007 | §3.3 | cangjie-coder | [ ] | diff_engine |
| T-EL-12 | 差异接口 | REQ-007 | §2.2 | cangjie-coder | [ ] | `GET /diff` |
| T-EL-13 | 审计包组装 | REQ-008 | §3.4 | cangjie-coder | [ ] | 审计包 |
| T-EL-14 | 审计事件写入 | REQ-008/012 | §2.4 | cangjie-coder | [ ] | 审计链路 |
| T-EL-15 | 报告数据模型 `ReportModel` | REQ-009 | §3.4 | cangjie-coder | [ ] | 模型 |
| T-EL-16 | GenUI 报告卡片 | REQ-009 | §3.4 | web-coder | [ ] | 卡片模板 |
| T-EL-17 | PDF 导出 | REQ-009 | §3.4 | python-l3 | [ ] | PDF 产物 |
| T-EL-18 | LaTeX 导出 | REQ-009 | §3.4 | python-l3 | [ ] | `.tex` 产物 |
| T-EL-19 | 脱敏器 | REQ-011 | §3.4 | cangjie-coder | [ ] | redactor |
| T-EL-20 | 降级声明与首页占位 | REQ-010 | §3.4 | cangjie-coder | [ ] | 降级文案 |
| T-EL-21 | 权限校验与越权审计 | REQ-012 | §7 | cangjie-coder | [ ] | 权限链路 |
| T-EL-22 | 权限登记 `ai4s:run/export/replay` | REQ-012 | §7 | 主控 | [ ] | 权限 SQL |

> 执行角色映射：快照/复跑/差异/渲染/脱敏等服务端实现 → `python-l3`；仓颉侧接口、权限校验与落库接线 → `cangjie-coder`；GenUI 卡片 → `web-coder`；L1/L2 用例 → `tester`；权限 SQL、编排与验收 → `主控`。表中旧标注以本映射为准。
| T-EL-23 | L1 单测（快照/复跑/差异/脱敏） | 全部 | §10 | 主控 | [ ] | 测试记录 |
| T-EL-24 | L2 冒烟：与 CB、LV 联调 | REQ-004/008 | §2.1 | 主控 | [ ] | 联调报告 |
| T-EL-25 | L3 演示：AC1/AC2/AC6/AC7 | 全部 | §10 | 主控 | [ ] | 演示脚本 |

## 任务依赖关系图

```
T-EL-01 → T-EL-02 → T-EL-03 → T-EL-04 → T-EL-05 → T-EL-06 → T-EL-07
                                    └→ T-EL-08 → T-EL-09 → T-EL-10
T-EL-03 → T-EL-11 → T-EL-12
T-EL-03 → T-EL-15 → T-EL-16/17/18
T-EL-13 → T-EL-14
T-EL-15 → T-EL-19 → T-EL-20
T-EL-07 & T-EL-10 → T-EL-21 → T-EL-22
T-EL-22 → T-EL-23 → T-EL-24 → T-EL-25
```

## 任务详细说明

### T-EL-01 读取账本与规范
- 目标：确认 IF-03a~e、AC1/AC2/AC6/AC7、插件路由机制。
- 步骤：读 `SPECS_INDEX` §2/§3/§5；读 `docs/uctoo-v4/uctoo-v4-api-specification.md`；读 `external_plugin_route_gateway` 与 `plugin_route_scanner` 的挂载方式。
- 验收：能说明插件如何暴露 `/api/v1/ai4s/*`。

### T-EL-02 插件骨架
- 目标：可安装、可卸载、路由可被发现。
- 步骤：`plugingen --mode process`；确认路由注册；确认卸载后路由消失。
- 验收：安装后 `GET /api/v1/ai4s/runs` 返回 200 空列表。

### T-EL-03 快照模型
- 目标：REQ-EL-001。
- 步骤：定义 JSON schema（含 schemaVersion）；按固定 canonical 规则计算 `runFingerprint`；落 `artifact_type='data'`，`verification_result.kind='ai4s_run'`。
- 验收：同一输入两次创建得相同哈希；不同种子得不同哈希。

### T-EL-04 五要素校验
- 目标：REQ-EL-003。
- 步骤：逐项校验并返回缺失清单；`codeCommit` 做格式与存在性校验。
- 验收：缺 `seeds` 返回 400 且只列缺失字段。

### T-EL-05 创建接口与幂等
- 目标：REQ-EL-001。
- 步骤：实现 `POST /runs`；5 秒窗口幂等键 `projectId+goal+paramsHash`。
- 验收：连续两次相同请求返回同一 `runId`。

### T-EL-06 状态机
- 目标：REQ-EL-002。
- 步骤：实现单向迁移；拒绝修改五要素；记录迁移审计。
- 验收：`succeeded` 后尝试改参数返回 409。

### T-EL-07 查询与分页
- 目标：REQ-EL-012 的可见范围。
- 步骤：按项目过滤；默认 20 条，上限 100；支持时间与状态过滤。
- 验收：非成员查询返回空集或 403（按项目策略）。

### T-EL-08 复跑编排
- 目标：REQ-EL-004/006。
- 步骤：读快照；比对 `envLock.hash`；调 `compute-bridge` 执行；调 `lean-verification` 复验。
- 验收：依赖升级后复跑返回 `env_mismatch` 且不执行。

### T-EL-09 一致性判定
- 目标：REQ-EL-005。
- 步骤：数值按相对容差 1e-6 + 绝对容差 1e-9 + 结构一致性三判据；输出逐项明细；证明状态必须完全一致。
- 验收：篡改一个参数值 → 判定 `inconsistent` 并定位字段。

### T-EL-10 复跑接口
- 目标：REQ-EL-004。
- 步骤：`POST /runs/{id}/replay`；10 分钟幂等。
- 验收：重复点击复跑不产生两条复跑记录。

### T-EL-11 差异引擎
- 目标：REQ-EL-007。
- 步骤：JSON Pointer 路径差异；五维固定；上限 2000 条后汇总。
- 验收：抽 3 项核对路径与值正确。

### T-EL-12 差异接口
- 目标：REQ-EL-007。
- 步骤：`GET /runs/diff?a=&b=`；校验同项目。
- 验收：跨项目返回 403 或 `cross_project_denied`。

### T-EL-13 审计包
- 目标：REQ-EL-008。
- 步骤：打包快照、执行证据、产物清单、证明状态、复跑结论；缺产物写 `missing_artifacts.json`。
- 验收：解压后五类文件齐全。

### T-EL-14 审计事件
- 目标：REQ-EL-008/012。
- 步骤：对 created/replayed/exported/denied 四类动作写事件；不可删除。
- 验收：审计查询可见四类动作。

### T-EL-15 ReportModel
- 目标：REQ-EL-009。
- 步骤：定义统一模型；三渲染器只读该模型。
- 验收：模型字段覆盖元信息/参数/数据/图表/统计/证明/复跑/降级。

### T-EL-16 GenUI 卡片
- 目标：REQ-EL-009 + AC2。
- 步骤：实现公式卡、曲线卡、对照表卡、实验记录卡四类模板；动作回传。
- 验收：卡片 state 回传进入下一轮。

### T-EL-17/18 PDF 与 LaTeX
- 目标：REQ-EL-009 + AC6。
- 步骤：HTML→PDF；LaTeX 模板；图表嵌入；首页降级声明。
- 验收：PDF ≤30 秒（演示机、10 张图、A4）；`.tex` 生成 ≤5 秒，不要求现场编译 LaTeX。

### T-EL-19 脱敏
- 目标：REQ-EL-011。
- 步骤：路径映射为逻辑名；正则识别密钥样式；输出脱敏报告。
- 验收：扫描导出文本无绝对路径。

### T-EL-20 降级声明
- 目标：REQ-EL-010。
- 步骤：`degraded=true` 时首页插入声明；无证明时不显示徽标。
- 验收：构造降级 Run，三形态首页均含声明。

### T-EL-21/22 权限与登记
- 目标：REQ-EL-012。
- 步骤：校验项目成员；审计角色只读；登记三个能力。
- 验收：审计角色点击复跑返回 403 且审计留痕。

### T-EL-23~25 测试、联调、演示
- 目标：L1 覆盖四个核心服务；L2 与 CB/LV 打通；L3 演示 AC1/AC2/AC6/AC7。
- 验收：AC1、AC2、AC6、AC7 全绿。

## 需求覆盖追踪矩阵

| 需求 | 覆盖任务 | 状态 | 备注 |
|---|---|---|---|
| REQ-EL-001 | T-EL-03/05/07 | 全覆盖 | 创建与查询 |
| REQ-EL-002 | T-EL-06 | 全覆盖 | 不可变 |
| REQ-EL-003 | T-EL-04 | 全覆盖 | 五要素 |
| REQ-EL-004 | T-EL-08/10 | 全覆盖 | 复跑 |
| REQ-EL-005 | T-EL-09 | 全覆盖 | 一致性 |
| REQ-EL-006 | T-EL-08 | 全覆盖 | 环境不一致拒绝 |
| REQ-EL-007 | T-EL-11/12 | 全覆盖 | 五维差异 |
| REQ-EL-008 | T-EL-13/14 | 全覆盖 | 审计包 |
| REQ-EL-009 | T-EL-15/16/17/18 | 全覆盖 | 三形态 |
| REQ-EL-010 | T-EL-20 | 全覆盖 | 降级声明 |
| REQ-EL-011 | T-EL-19 | 全覆盖 | 脱敏 |
| REQ-EL-012 | T-EL-07/14/21/22 | 全覆盖 | 权限与审计 |

## 验收检查清单（终验）

- [ ] spec 全部 REQ 有实现且验收条件通过
- [ ] DFX：创建 200 毫秒、复跑启动 5 秒、PDF 30 秒、快照 ≤1 MB 实测
- [ ] 复用项未被重写（产物表、路由网关、权限均为调用；`doc-helper` 仅摘要）
- [ ] 编译/类型检查/lint 通过（人工确认）
- [ ] spec/design/tasks 与实现一致
- [ ] L2/L3：AC1、AC2、AC6、AC7 全绿；降级 Run 三形态首页均有声明

## 修订记录

| 日期 | 轮次 | 触发来源 | 改动文件 | 验证结果 |
|---|---|---|---|---|
| 2026-12-01 | 1 | 主工程拆分 | spec/design/tasks 初稿 | 待闸口 confirm |
| 2026-12-02 | 2 | 第二轮独立评审 | 按 R2 修订：容差统一 1e-6+1e-9、runFingerprint 回写 spec、`.tex` 改为 ≤5 秒生成不要求现场编译、doc-helper 限定摘要、降级文案固定 | 契约校验通过；待人工 confirm |
