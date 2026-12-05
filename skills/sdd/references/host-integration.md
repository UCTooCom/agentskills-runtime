# 宿主集成（路由 / 复用底座 / 二次开发底座）

> 由 SKILL.md 按需加载。何时读：要调 HTTP 入口、查表/引擎复用、或在 runtime / uctoo 内做二次开发时。
> 本文件是**宿主相关**内容；技能方法论本身不依赖这些细节，迁移到其他宿主时只需替换本文件。

## 路由（宿主侧实际注册）

| 方法 | 路径 | 用途 |
|---|---|---|
| POST | `/api/v1/uctoo/sdd/start` | 幂等取/建工程（`sdd_projects.current_stage=init`） |
| POST | `/api/v1/uctoo/sdd/run` | **异步**编排；可选 `stage` 指定从哪一步开始 |
| POST | `/api/v1/uctoo/sdd/run-stage` | **同步**跑单个指定阶段（阻塞到执行者返回：主 agent 直执行或子 agent，探针/联调用） |
| POST | `/api/v1/uctoo/sdd/review` | 闸口决策回执（confirm/revise/abandon） |
| GET | `/api/v1/uctoo/sdd/status[/:featureName]` | 查询工程实例（`sdd_projects`） |

> 早期设计稿的 `gen-{research,spec,design,task,code,test}` / `spawn-subagent` / `projects/:feature_name` **从未实现**，
> 相关声明已从 `COMPOSITION.yaml` / `plugin.yaml` 删除。真实入口只有上表五个。

> 执行者（5 → 2）：research / test 真派生子 agent；spec / design / task / code 由主 agent 直执行。
> 文档步直执行需 `agent_id`，缺省时接口直接 400（文档子 agent 声明已删除，不回退派生）；
> `config.json` 的 `directDocStages=false` 仅用于回滚，启用前须恢复 `agents/*.md`。

## 复用底座声明（不重复实现）

- 表：`agent_tasks`（权威态）/ `agent_contexts`（检查点）/ `long_running_task_artifact`（文档正文）/ `agent_approvals`（闸口留痕）/ `agents`（只读，查子 agent 定义）/ `sdd_projects` / `sub_agent_invocations`
- 引擎：COMPOSITION 编排引擎、决策框架、`code-gen-verifier`、宿主 SSE/WS 进度通道
- 数据访问：插件侧经 `host.db` 服务代理读写；两张新表的宿主侧五层模块由 `crudgen` 生成（见 `logs/crud.md`）

## 二次开发底座优先（uctoo 规范 + 确定性代码生成工具）

**适用判据**：只要迭代落点仍在 agentskills-runtime / uctoo 之内（新模块、新表 CRUD、管理界面、新插件），就按"**先对齐规范 → 再跑工具生成骨架 → 最后最小适配**"走，不要一上来手写。

SDD 不重复叙述规范条款，只负责把执行者引到规范源：

| 阶段 | 规范源 / 工具 | 位置 |
|---|---|---|
| 规范 | `uctoo-dev-manual`（渐进式六层文档） | `skills/uctoo-dev-manual/` |
| 接口 | `uctoo-v4-api-specification.md` | `docs/uctoo-v4/` |
| 表 / 字段 | `uctoo-database-design-specification.md` | `docs/uctoo-v4/` |
| 五层 CRUD（PO/DAO/Service/Controller/Route） | `uctoo-v4-module-development.md`、`uctoo-v4-orm-specification.md` | `docs/uctoo-v4/` |
| 中间件 / 路由 / 架构 | `uctoo-v4-middleware-guide.md`、`uctoo-v4-architecture.md` | `docs/uctoo-v4/` |
| 权限与行级可见范围 | `user-permission-system.md`、`row-level-permission-system.md` | `docs/uctoo-v4/` |

工具链（`cjpm run --skip-build --name <包名> --run-args "<参数>"`，都是宿主工程内可运行包）：

```
loaddbinfo  →  plugingen（优先，插件）
             →  crudgen（仅宿主 src/app/ 公共基础设施）
             →  crudweb（Web 管理界面）
下线：pluginuninstall（对称，别手删 skills/{name} 留 DB 痕迹）
```

三条选工具判据：**能做成插件就做插件**（宿主 `src/app/` 是存量冻结、只减不增，别往里加东西）；**crudgen 只补宿主公共基础设施**；**生成物是骨架，在它上面改，不推倒重写**。

落地文档见 `prompts/code.md「二次开发底座优先」`、`prompts/task.md` 硬约束、`templates/tasks-template.md「开发规范（全任务强制遵守）」` 三处，编码步与任务步都以它们为准。
