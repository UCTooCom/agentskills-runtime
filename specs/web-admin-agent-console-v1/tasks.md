# 智能体管理模块（web-admin Agent Console）任务分解

- 生成日期 / 版本 / 状态：2026-11-17 / 1.1 / **code 完成，静态检查 PASS；生产构建与浏览器实测待用户本地回传（主 agent 亲自执行，未委派子智能体）**
- 上游：`spec.md`（REQ-AGENTCON-01~08）、`design.md`
- 预计任务：11 条，单工程六步跑通，不拆子系统

## 任务清单

| ID | 任务 | 需求 | 状态 | 产出 |
|---|---|---|---|---|
| T-01 | research：现状与后端契约核实 | 全部前置 | `[x] 完成` | `research.md` |
| T-02 | spec / design / tasks 文档 | 全部前置 | `[x] 完成` | `spec.md`、`design.md`、本文件 |
| T-03 | 新建 `runtime-agent-api.ts`（Model CRUD 封装 + 拆壳） | REQ-04 | `[x] 完成` | `agent_console/runtime-agent-api.ts` |
| T-04 | 新建中英 locale + 全局挂载 | REQ-05/06/07 | `[x] 完成` | `agent_console/locale/*`、`src/locale/*` |
| T-05 | 新建 `AgentFormDialog.vue`（增改弹窗 + 差异提交 + 数字转换） | REQ-03/04 | `[x] 完成` | `agent_console/AgentFormDialog.vue` |
| T-06 | 新建 `AgentList.vue`（两列卡片 + 分页搜索 + CRUD + 状态徽标） | REQ-02/03/04/05/06 | `[x] 完成` | `agent_console/AgentList.vue` |
| T-07 | web-admin 静态注册路由 `ai/agent_console` | REQ-07 | `[x] 完成` | `router/constant.ts` |
| T-08 | PC `AgentsView.vue` 改 WebEmbed 嵌入 | REQ-01 | `[x] 完成` | `pc-client/.../AgentsView.vue` |
| T-09 | 新建 `agent_console/README.md` 改造说明 | 交付物 | `[x] 完成` | `agent_console/README.md` |
| T-10 | 聚焦 vue-tsc + git diff --check | REQ-08 | `[x] PASS` | 本次文件除 `$t` 假阳性外 0 错误；diff --check 通过 |
| T-11 | test-report + 工作日志收口 | 全部 | `[x] 完成` | `test-report.md`、日志 |

## 依赖关系

```
T-01/T-02 (文档)
   ├─ T-03 (API) ──┐
   ├─ T-04 (locale)┼─ T-06 (List) ─ T-10 (检查) ─ T-11 (收口)
   └─ T-05 (Form) ─┘
T-07 (路由) ─┐
T-08 (PC) ───┼─ 与 T-06 并行，收口前均需完成
T-09 (README)
```

## 需求覆盖矩阵

| 需求 | 任务 | 覆盖 |
|---|---|---|
| REQ-AGENTCON-01 PC 菜单跳转 | T-08 | 全覆盖 |
| REQ-AGENTCON-02 两列卡片 + 分页搜索 | T-06 | 全覆盖 |
| REQ-AGENTCON-03 CRUD | T-03 / T-05 / T-06 | 全覆盖 |
| REQ-AGENTCON-04 落盘同步 | T-03 / T-05 / T-06 / T-09 | 全覆盖（删除边界透明） |
| REQ-AGENTCON-05 真实状态显示 | T-04 / T-06 | 全覆盖 |
| REQ-AGENTCON-06 删除边界透明 | T-04 / T-06 | 全覆盖 |
| REQ-AGENTCON-07 路由 + locale 接线 | T-04 / T-07 | 全覆盖 |
| REQ-AGENTCON-08 红线 | 全任务 | 全覆盖 |

**自检**：8 条 REQ 全部有任务承接，无游离任务。

## 开发规范（全任务强制遵守）

- 所有 Node 命令在仓库根 `D:\UCT\projects\uctoo` 执行；AI 不跑 `cjpm`。
- 不新增 npm 依赖、不跑 `pnpm install`、不引入 React、不改后端、不碰 `src/App.vue`。
- `dedupe: ['vue']` 保持；`@vue/shared` 不加入；既有三条 alias / `-kit` shim 不破坏。
- OpenTiny 组件：Modal 用 `modelValue`（`TinyDialogBox` 用 `visible`）；查组件 API 先 grep 项目实例再读 d.ts。
- 编码前依据须为源码事实（本工程 research 已核实 agent 路由 / AOP / Model / status 语义），禁止凭印象猜 API。
- 交付物必须落盘，不只在回复里描述。

## 修订记录

| 日期 | 版本 | 变更 | 说明 |
|---|---|---|---|
| 2026-11-17 | 1.0 | 主 agent 亲自撰写 research/spec/design/tasks（用户显式不委派子智能体） | 编码准入完成 |
| 2026-11-17 | 1.1 | T-03~T-11 完成；code 阶段收口，静态检查 PASS | 生产构建与浏览器实测待用户本地回传 |
