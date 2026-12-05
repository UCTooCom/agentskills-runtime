# JSON 库统一（json-lib-unification）— 任务分解

> 版本：v1.0　创建日期：2026-09-13
> 关联：[`spec.md`](./spec.md)（需求规格）、[`json-lib-inventory-and-unification-analysis.md`](./json-lib-inventory-and-unification-analysis.md)（分析报告）
> 实施原则：**复用优先**、**分批可回滚**、**冻结先行**、**不碰 vendored 内部**
> 仓颉代码编写须使用 cangjie-coder 技能，**严禁运行 cjpm build**（编译由人工在独立 cmd 执行）。

---

## 0. 前置基线（已完成，本轮交付）

- [x] **Ch0.1** 盘点四套 JSON 库在一方代码与 vendored 库的分布
  - 扫描 `src/`+`skills/`+`libs/` 共 3660 个 `.cj`；正则匹配 `import` 语句。
  - 一方：`stdx.encoding.json` **393** / `json4cj` **83** / `jsonvalue` **30** / `kaca_json` **0**。
  - vendored：`stdx` **143** / `json4cj` **34** / `jsonvalue` **31** / `kaca_json` **11**。
- [x] **Ch0.2** 验证 `json4cj` 与 `stdx.encoding.json` 的同源关系
  - `libs/json4cj/src` 内 **31 个文件** 引用 `stdx.encoding.json`；`cjpm.toml` 自述 "compile-time macro code generation"。
  - 结论：json4cj = **宏生成层 + stdx DOM 运行时**，非独立引擎。
- [x] **Ch0.3** 验证 `kaca_json` 零 stdx 依赖与能力完备度
  - `README.md` 首句："本项目 不依赖 stdx"；`cjpm.toml` 的 `[dependencies]` 为空；`output-type = "static"`。
  - 测试：RFC8259/ECMA-404 **18/18**、JSON5 **9/9**、一致性门禁 **4/4**、全量 **43/43**。
- [x] **Ch0.4** 确认 `kaca_json` 的引用来源
  - 引用者全在 `libs/http_lib/`（`cjpm.toml` + `src/message/json_helper.cj` + examples）；**一方代码零使用**。
- [x] **Ch0.5** 确认 `jsonvalue` 的约束来源
  - `libs/cordis-cj/cordis_plugin/src/plugin_runtime.cj:115`：`public func invoke(service, method, args: Array<JsonValue>)`。
- [x] **Ch0.6** 确认 http_lib 迁移已落地、stdx.net.http 一方残留为零
  - 宿主 `cjpm.toml` 含 `http_lib` 依赖与 `http=cj` cfg；`src/` 中 `import stdx.net.http` **0 个文件**。

---

## 1. 现状文档化（本轮交付）

- [x] **Ch1.1** 输出分析报告
  - `json-lib-inventory-and-unification-analysis.md`：四套库画像、分布热力图、历史动因、选型矩阵、分阶段路径、风险缓解、附录（bug 实证 + 统计口径）。
- [x] **Ch1.2** 输出需求规格
  - `spec.md`：背景动机、目标/非目标、选型结论、10 条功能需求、5 条非功能需求、7 条约束、验收标准。
- [x] **Ch1.3** 输出任务分解（本文件）

---

## 2. Phase 0：冻结与护栏（立即可做，零风险）

- [ ] **Ch2.1** 建立 JSON 库使用面基线脚本
  - 新建 `tests/json/json_lib_guard.py`：扫描一方代码（`src/`+`skills/`）的 `import json4cj` / `import stdx.encoding.json` / `import jsonvalue` 文件数。
  - 基线冻结值：`json4cj`=83、`stdx.encoding.json`=393、`jsonvalue`=30（允许**减少**，新增即 FAIL）。
  - 输出格式与既有 `cj_balance.py`/`cj_callcheck.py` 风格一致（便于统一自检）。
- [ ] **Ch2.2** 将护栏接入既有自检流程
  - 与 `tests/lrt/*.py` 并列，作为编译前静态闸门之一。
- [ ] **Ch2.3** 更新编码规范文档
  - 位置建议：`docs/conventions/json-lib-usage.md`（或项目既有的规范目录）。
  - 内容：四套库的适用边界、新代码一律 kaca_json、过渡期别名写法、禁止事项。

---

## 3. Phase 1：新代码全面采用 kaca_json（低风险）

- [ ] **Ch3.1** 编写 kaca_json 使用示例/适配薄层（可选）
  - 视需要封装 `jsonx.cj`（`parse`/`stringify`/`path`），屏蔽库差异，便于未来再切换。
  - 注意：若封装，须同时约束「不得在薄层外直接 import 其它 JSON 库」。
- [ ] **Ch3.2** 在新增 controller/service/skill/tool 中落地 kaca_json 实践
  - 从本轮之后的**新文件**开始强制执行；已有文件不回溯。

---

## 4. Phase 2：`jsonvalue` → `kaca_json` 收敛（成本最低，优先做）

- [ ] **Ch4.1** 试点：`skills/long-running-task`（21 文件，39 单测保护）
  - 目标：**内部业务 JSON 逻辑全部改用 kaca_json**；`jsonvalue` 仅保留在 `ctx.invoke` 出入参边界。
  - 涉及文件（一方 `jsonvalue` 使用者，共 30 个，其中本技能 21 个）：
    - `lrt_anti_regression_registry.cj` / `lrt_artifact_verifier.cj` / `lrt_checkpoint_store.cj`
    - `lrt_composition_runner.cj` / `lrt_degradation.cj` / `lrt_event_emitter.cj`
    - `lrt_executor.cj` / `lrt_handlers.cj` / `lrt_intervention_service.cj`
    - `lrt_issue_classifier.cj` / `lrt_persist_service.cj` / `lrt_planner.cj`
    - `lrt_script_runner.cj` / `lrt_self_evolution.cj` / `lrt_trace_log.cj`
    - `lrt_trigger_bridge.cj` / `lrt_verifier.cj` / `main.cj`
  - **技术要点**：
    - `LrtPersistService` 是 host.db 网关，其 `HashMap<String, JsonValue>` 是 jsonvalue 类型 → 需在边界处转换。
    - `ctx.invoke` 第三参 `Array<jsonvalue.JsonValue>` 不可改 → 出入参转换层须显式且集中。
    - `lrt_composition_runner.cj` 另有 **YAML（stdx JsonObject）** 一侧 → 三方共存，须仔细划清边界。
  - **验收**：`cj_balance` + `cj_callcheck` + `lrt_harness --suite unit`（当前 39 PASS）全绿；且 `jsonvalue` 使用面从 30 下降。
- [ ] **Ch4.2** 试点结论评估 → 决定是否推广
- [ ] **Ch4.3** 推广到其余 jsonvalue 使用点
  - `skills/codelabs`（2）、`skills/due_diligence_agent`（3）
  - `src/app/services/lrt/lrt_plugin_client.cj`、`src/plugin/cordis_host_services.cj`、`src/plugin/external_plugin_route_gateway.cj`、`src/plugin/integration/cordis_l3_check.cj`、`src/plugin/lrt_event_relay.cj`、`src/plugin/tools/plugingen/*`（2）

---

## 5. Phase 3：主流量 `stdx.encoding.json` → `kaca_json`（高成本，分批）

- [ ] **Ch5.1** 制定分批清单（按模块，建议顺序：工具类 → 服务层 → 控制器 → Agent 核心）
- [ ] **Ch5.2** 编写 YAML↔JSON 边界适配层
  - `yaml4cj.yaml.decode` 产出 **stdx `JsonObject`**；迁移到 kaca_json 后需转换。
  - 已知受影响点：`lrt_composition_runner.cj`（`parseStep`/`optString`/`scalarToString`/`stringArray`）。
- [ ] **Ch5.3** 逐批迁移（每批独立验收 + 可回滚）
- [ ] **Ch5.4** 迁移后复核统计基线

---

## 6. Phase 4：ORM 层（长期课题，本轮不承诺）

- [ ] **Ch6.1** 评估在 kaca_json 之上重建宏 serde 的可行性（对标 `@JsonSerializable`）
- [ ] **Ch6.2** 或评估改造 `crudgen`/`CrudGenerator` 直接产出 kaca_json 版 PO 存取代码
- [ ] **Ch6.3** 输出结论；在结论前 `json4cj` 保留在依赖图中

---

## 7. 进度概览

| 章 | 进度 | 说明 |
|---|---|---|
| §0 前置基线 | **6/6 = 100%** | 盘点、同源验证、kaca_json 验证、引用确认、约束确认 |
| §1 现状文档化 | **3/3 = 100%** | 分析报告 + spec + tasks |
| §2 Phase 0 冻结护栏 | 0/3 = 0% | 待启动（建议下一轮） |
| §3 Phase 1 新代码 | 0/2 = 0% | 待启动 |
| §4 Phase 2 jsonvalue 收敛 | 0/3 = 0% | 试点建议优先 |
| §5 Phase 3 主流量迁移 | 0/4 = 0% | 高成本，后期 |
| §6 Phase 4 ORM | 0/3 = 0% | 长期课题 |
| **合计** | **9/24 = 37.5%** | 本轮完成 §0+§1（文档化阶段收官） |

---

## 8. 后续建议顺序

1. **§2 Phase 0 冻结护栏**（零风险、防扩散，应最先做）
2. **§4 Phase 2 试点**（选 `long-running-task`，动机最直接、失败成本低）
3. **§3 Phase 1 规约落地**（与 §2 同步）
