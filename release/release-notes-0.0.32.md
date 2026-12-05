# AgentSkills Runtime v0.0.32 发布说明

**发布日期**: 2026-12-04
**版本**: 0.0.32
**代号**: Config Single Source · Capability Intersection · ORM Null Safety（配置单一真相源 · 能力交集 · ORM NULL 安全）
**平台**: Windows x64, Linux x64, macOS x64/ARM64
**上一版**: [v0.0.31](./release-notes-0.0.31.md)（2026-11-07）

> 本版是 0.0.31 之后近一个月收敛迭代的一次集中交付。四条主线：**① 系统配置同步（`system-config-sync-v1`）** 落地——`.env` 唯一真相源、Gateway 单一写入口、config 表投影，把双向同步改成"一向写入、多向投影"，冲突源头消失，配套 8 列增量 DDL 与完整回归；**② 智能体身份与委托（`agent-rbac-delegation-v1`）** P0~P3 四阶段编码全部落盘——P0 会话隔离闸口已开、P1 委托凭据实证通过、P2 物化审计实证完成、P3 能力交集编码落盘但闸口仍关闭（shadow 模式）；**③ f_orm NULL 修复**——同步上游 fountain issue #63 的 `toMap()` 可空判定修复到本仓 vendored 1.0.45，6 处调用点适配 `Option<T>`，实测 `config.total` 由恒 0 恢复到真实值、NULL 键状态由 404 变 200；**④ 大模型通道探活治理**——周期由硬编码 60 秒改为 `env` 可配（默认 3600 秒）+ 事件驱动四触发点 + 熔断窗口化，日志 WARN 从日均 27,360 行降到 0。另恢复"未登录不可聊天"拦截（实测已返回确定性登录提示与链接）、关闭 DEV 期批量 API 契约自检消除普通用户访问页面时的红叉提示，并修复 LRT 长期任务若干卡死问题。

---

## 重大变更

### 1. 系统配置同步（`system-config-sync-v1`）：`.env` 唯一真相源

此前配置存在双向同步：管理页改 config 表会被下次启动的 `.env → config` 同步覆盖，API/CLI 又有多条各自写库的旁路，冲突无法收敛。本版按 SDD 工程改造为**单一写入口 + 多向投影**：

- **真相源唯一**：敏感项只有 `.env` 是真值，config 表只存掩码 `***`；`startupSync()` 统一 `.env → config` 单向投影。普通键也以 `.env` 优先，冲突时非敏感键直接取 `.env` 值。
- **单一写入口 `ConfigWriteGateway`**：新增单条 / 批量 / 删除三条写路径，统一做配置类型校验（`validation_rule`）、`editable=false` 拦截（40901）、敏感键判定与三态生效状态（`effective_value` / `declared_value` / `pending_restart`）。删除也是写操作，同样受 `editable` 约束。
- **敏感值不再明文落日志**：`ConfigValidator` 6 处日志去掉 `${value}`；`operate_log` 走中间件脱敏；历史 `operate_log` 用户拍板选 A——不动旧数据。
- **审计复用既有 `sync_log`**：不新建审计表，补 `WriteSource` 9 值映射、`creator` 由写死的 `sync_system` 改真实来源。
- **PC 侧对齐**：`env-generator.ts` 改为只补缺失键、不覆盖已有非空值，避免每次启动全量重写抹掉用户配置。

**数据库变更**：`sql/incremental/20261130_config_sync_metadata.sql`（config 表 8 列）、`sql/incremental/20261201_config_repair_editable_status.sql`。均为增量脚本，无破坏性 DDL；执行后需跑 `loaddbinfo`，再按需重生成 CRUD 代码。

**回归结果**：基础套件 `24 PASS / 1 FAIL / 0 SKIP`、扩展套件 `18 PASS / 0 FAIL / 3 SKIP`。唯一 FAIL 为 `TC-C4`（reload 成功但取 fallback 值），属规格明确允许的降级，与上一轮同一项同一原因；3 个 SKIP 为 PERF 组在 CPU 满载环境下的环境跳过。测试残留按脚本清理后基线 10 项全一致（config 表存量 66、非测试键 59、探活键 3600/7200 等），真实配置零污染。

### 2. 智能体身份与委托（`agent-rbac-delegation-v1`）：P0~P3 全部编码落盘

| 阶段 | 状态 | 交付 |
|---|---|---|
| P0 会话隔离 | ✅ 闸口已开（2026-11-24） | 多用户并发串号修复：协议会话键 `u:{userId}`、SSE 独立 `sessionId`、事件桥按会话分槽；真并发实测通过 |
| P1 委托凭据 | 🔵 签发/撤销/脱敏实证通过 | 委托 token 按 agent 实例派生、撤销跨用户隔离、日志只记 `userIdHash`；全量闸口仍待补测 |
| P2 物化审计 | ✅ 三任务实证完成（2026-11-28） | 审计四元组首次真实落值四列全对；物化幂等实测通过 |
| P3 能力交集 | 🔵 编码落盘（2026-12-03） | 13 个代码文件 + 迁移脚本已执行；**闸口未开**，`enforce=false`（shadow 模式） |

**P3 做了什么**：agent 声明的能力必须与人类有效权限同时满足才放行。路由级由 `RequirePermissionMiddleware` 新增 `40303` 判定，工具级由 `AgentToolPermissionGate` 判定（未注册工具 fail-closed），身份一律从服务端 `TokenManager["u:"+userId]` 取，前端带来的普通 token 拿不到委托身份。缓存失效走 `AgentCapabilityCacheInvalidator`，复用 `ToolPermissionRegistry` / `PermissionChecker` / `OperateLogService.resolveDelegationTuple`，不另造一套。

**一处重要勘误**：初稿假设 `database.uctoo.<表>:<动作>` 要映射成三段式 `uctoo:<表>:<动作>`，实测证伪——库内 `permissions` 表根本没有三段式形态，真实存在的是纯表名（`database.uctoo.agents`，type=1 菜单），且 RBAC 侧无前缀继承。按初稿做会让 6 个 agent 中 5 个命中数为 0、enforce 一开近乎全量拒绝。定稿语义是**resource 即 RBAC 权限名、action 只是标注维度**，已回填 `design.md §4.5.1`。

**存量迁移**：`sql/incremental/20261121_agent_capability_migrate.sql` 已实际执行，13 项声明 / 13 项映射（100%）、非法形态 0、未映射 0；`agents` 6 行、`permissions` 441 行、`role_has_permission` 54 行迁移前后一致，本次为校验型迁移（0 行改写）。

**零回归验证**：`verify_p3_intersection.py` 15 PASS / 0 FAIL / 0 SKIP（Z 组零回归、S 组 shadow、D 组存量映射、L 组日志形态）。判据口径按规格原文：**40301 是既有 RBAC 拒绝，P3 只新增 40303**，因此 Z 组判据是"无 40303"而非"不 403"。

> 包依赖红线：`magic.tool` 不能反向依赖 `magic.app.services.uctoo` ⇒ 能力提供者接口声明在 `magic.tool`，由组合根注入。shadow 开关读的是**进程环境**，改 `.env` 必须重启 runtime 才生效。

### 3. f_orm NULL 修复：同步上游 issue #63

`QueryResult.toMap()` 原先按驱动上报的 `typeName` 字符串选访问器，误判非空即调 `get<T>()`，遇 NULL 抛异常；`mapList()` 逐行 `toMap()` ⇒ **一行坏整批抛**，表现为 `/sync/summary` 的 `config.total` 恒 0、NULL 键状态查询 404。

**根因三层**：PG `RowDescription` 不含列级可空约束（只有 `DataRow` 带行级 NULL 位图）⇒ 驱动 `PgColumnInfo.nullable` 恒 `true`；取值层 `getOrNull` 本身清白；错在 f_orm 完全忽略 `nullable`、按 `typeName` 猜。

**修复**：同步上游 commit `9e3dc502`（「fix(orm): 修复 toMap 忽略列可空属性导致的异常」，17 增 1 删、只改 `QueryResultWrap.cj`）到本仓 vendored 1.0.45——14 个 `where nullable => getOrNull<` 分支逐字一致，本地保留 `SqlTimestampTz` 扩展。**不整体升级**：上游 master 已改用 cjc 1.2.0 并重构了取值器与测试依赖，与我们的 1.1.3 / 1.0.45 不兼容。

**破坏性变更（升级必读）**：驱动 `nullable` 恒 `true` ⇒ 修复后原生 SQL `mapList()` 的 map 值**一律是 `Option<T>`**，包括库里 NOT NULL 的列。已适配 6 处调用点：`ConfigSyncStatus`、`PublicCompaniesController`、`ConfigProjectionWriter`、`ConfigWriteMetadata`、`ConfigWriteValueGuard`、`cordis_host_services.anyToJsonValue`（后者原先会把 `Option<Int64>` 静默降级成 `JsonValue.Null`，造成数据无声丢失）。此前 A 方案的 `coalesce` 兜底保留不撤，双保险。

**实测**：修复前 `/sync/summary` `config.total=0`、NULL 键 404；修复后 `config.total=66`（测试写入后 67/83）、NULL 键 200、日志异常 0。新增 5 个仓颉回归用例与 `verify_f_orm_nullable.py`（5 静态 + 5 黑盒），静态检查 5/5 PASS。

> 上游 C-2（`mapList()` 逐行容错、行号定位、`mapListLenient`）截至本版上游 master 仍未实现——它比 C-1 更重要，"一行坏整批抛"是静默查不到数据的放大器。已在上游 issue #63 提案中反馈。

### 4. 大模型通道探活治理：60 秒硬编码 → 1 小时可配 + 事件驱动

原实现在 `main.cj` 两处 init 重载里各写死 `sleep(Duration.second * 60)`，每分钟对 21 个通道全量探活，其中 19 个根本没配 key。日均放大：`UPDATE llm_channel` 30,240 次、真实模型请求 2,880 次、`INSERT llm_channel_health` 2,880 行（该表累计 44,445 行且无清理）、WARN 日志 27,360 行，占运行日志 16.7%。**改 crontab 配置无效**——探活压根不在 crontab 表里。

**改造后**：

| 机制 | 落地 |
|---|---|
| 周期可配 | 新增 4 个 env：`CHANNEL_PROBE_INTERVAL_SEC=3600`（默认，原硬编码 60）／`CHANNEL_PROBE_FAIL_THRESHOLD=3`／`CHANNEL_PROBE_FAIL_WINDOW_SEC=7200`／`CHANNEL_PROBE_HISTORY_THROTTLE_SEC=60` |
| 事件驱动四触发点 | 配置变更（`ChannelRegistry.load()` 配置指纹：base_url / secret_ref / 密文 key / default_model，先 rebuild 再探活）、启动（首轮全量校正）、聊天失败（`WebMCPProtocol` 同步/流式 catch）、后台任务失败（`AgentExecutionExecutor`） |
| 统一写回 | `ChannelService.applyOutcome(code, ok, detail, ...)`，探活与事件回写共用，避免状态打架；配置缺失 `countFailure:false`，只写快照不翻状态 |
| 熔断窗口化 | `failStreak` 改为"自上次成功以来累计失败数" + 毫秒戳，判定时效与探活周期解耦 |
| 配置缺失计数归零 | `applyOutcome()` 的 `countFailure=false` 分支 `streak=0`——"没配 key"不是失败，避免用户配好 key 后第一次探测失败就立刻 degraded |

**实测收益**：周期轮次 1,440 → 24 轮/天；`UPDATE llm_channel` 30,240 → **48 次/天**；真实模型请求 2,880 → **48 次/天**；health 表新增 2,880 → **48 行/天**；WARN 27,360 → **0 行/天**；探活日志占比 15.3% → ~1%。改配置变更后 6 秒内 `probe_at` 更新、零外部请求，实测通过。

**回退**：`.env` 设 `CHANNEL_PROBE_INTERVAL_SEC=60` 即可，不必重出包。4 个新 env 已写入 `.env.example` 与 `pc-client/electron/modules/env-generator.ts`（PC 每次 runtime start 会全量重写 `.env`，不显式声明就会被抹掉）。

---

## 新增功能

### 未登录不可聊天：确定性登录提示（已实测）

此前 `WebMCPProtocol.cj` 的登录拦截整段丢失，只剩无人使用的 `FRONTEND_LOGIN_PATH` 常量，退出登录后仍可与智能体对话并收到真实回复。本版恢复：

- 新增 `_loginRequired` 标志，**仅 3 参构造（WebMCPController web 聊天路径）置 true**；2 参构造（McpController / AIP 互联，userId 本来就为空）保持 false——否则会误伤 agent 互联。
- 同步与流式 `completion/complete` 入口加 `_loginRequired && _userId.isEmpty()` 短路，直接返回 `completion.values`：「请先登录后继续使用。登录链接：`<FRONTEND_URL>/vue-pro/login`」。登录链接读既有 `FRONTEND_URL`（默认 `http://localhost:3031`），不新增配置项。
- 前端零改动：`eventStream.ts` 的 `completion.values` 兜底、`TinyRobotChat.vue` 的链接可点击渲染都在磁盘上，正好接住拦截帧。
- 悬浮聊天走 `POST /webmcp/mcp`、登录身份从 `req.locals["userId"]` 取，已登录用户不会被误判；WebSocket 路径是工具互联 transport、不发 completion，不受影响。
- **用户实测**：未登录用户聊天，智能体已确定性回复登录页面链接。

### 测试与验证工具（`scripts/tc/`）

| 脚本 | 用途 |
|---|---|
| `verify_f_orm_nullable.py` | f_orm NULL 修复静态 + 黑盒验证（5 静态 + 5 黑盒） |
| `verify_p3_intersection.py` | P3 能力交集只读验证（15 用例，GET + SELECT + 读日志） |
| `verify_login_required.py` | 未登录拦截静态核验（8 项，编译前免 token 免服务） |
| `verify_probe_governance.sh` | 通道探活治理只读验证（snapshot / check / observe / status / reset） |
| `tc_runner.py` / `tc_runner_ext.py` | 配置同步基础 / 扩展套件，扩展版支持 `--cleanup` 自动清理测试键 |

### crudweb 生成器三处修复

- 列名多余单引号修复（12-02）
- 模板合并"长文本折行"（12-01），config / entity 组件同步
- 模板跟进 `registerPageTool` 迁移，修复升级后 web build 失败

---

## 改进

### 关闭 DEV 期批量 API 契约自检（消除普通用户红叉提示）

`main.ts` 的 `runApiContractCheck()` 在开发期对 13 个 AI 实体逐个发 list 请求（均需 RBAC），普通用户（如 test1）访问任意页面都会连带收到十几个 403，被 `api/interceptor.ts` 的 GET 403 统一弹窗放大成满屏红色 ×。它只是开发期"模型↔API 字段一致性"诊断工具，对最终用户零价值。本版改为**默认关闭、显式开启**：仅当 `VITE_API_CONTRACT_CHECK=true|1` 时才运行，`.env.example` 补 `VITE_API_CONTRACT_CHECK=false`。用户复测确认红叉提示消失。

> aibuilder 页面自身请求（`tasks/public/home-stats`、`tasks/public/:limit/:page`、`company/public/:limit/:page`）均服务于页面显示，属必要请求；共用布局的 `messages/unread-count` 用于消息红点，一并保留。

### 长期任务（LRT）卡死与进度修复

- 状态机永久卡 `status=0` 根因修复；进度卡不显示修复（11-28）。
- 首回合卡死 L1 修复：`file_search` 大文件守卫，避免读大文件拖死首回合。
- `cli_execute` 阻塞修复：L0（工具命令层）+ L2（`invokeTool` 超时降级）。
- host.db 检查点查询放大导致宿主 OOM 修复（11-29）。
- 进度百分比分档校正（L2 阈值分档 + L3-a），实测实例闭环通过。

### 其他

- `web-admin` 首页启动白屏（`Cannot access 'constant' before initialization`）修复。
- aibuilder 头像下拉"管理后台"点击无反应修复。
- 控制台"大模型通道状态/切换（BYOK）"首卡片改造。
- `sdd` 技能升级 v1.4.0（子 agent 5→2，spec/design/task 改主 agent 直执行），四份工程文档按新口径全部校验通过。
- WebMCP 网页操作（Chrome / Edge 任意角色）全量实测通过：54 次 `tool_result handled`、0 次新增 `tool_call timed out`、11 个不同 sid 并存。

---

## 数据库变更

| 脚本 | 内容 | 类型 |
|---|---|---|
| `20261121_agent_delegation_rbac.sql` | 委托凭据与 RBAC 表结构（P1） | DDL + 权限 |
| `20261121_agent_capability_migrate.sql` | 存量 agent 能力声明归一化为 RBAC 权限名（P3 T-31） | 幂等 DML，已执行 |
| `20261130_config_sync_metadata.sql` | config 表 8 列（三态生效状态 / 写入来源 / 敏感标记等） | 增量 DDL |
| `20261201_config_repair_editable_status.sql` | editable / status 修复 | 增量 DML |

> 全部为增量、幂等脚本，**不含 DROP / 破坏性 DDL**。`20261130` / `20261201` 执行后务必 `loaddbinfo`，再按需重生成 CRUD 代码。P3 闸口未开前，本版能力交集逻辑仅在 shadow 模式运行，不产生实际拒绝。

---

## 迁移指南

### 从 v0.0.31 升级

1. **执行增量 SQL（幂等，按序执行）**
   ```bash
   psql -U postgres -d uctoo -f sql/incremental/20261121_agent_delegation_rbac.sql
   psql -U postgres -d uctoo -f sql/incremental/20261121_agent_capability_migrate.sql
   psql -U postgres -d uctoo -f sql/incremental/20261130_config_sync_metadata.sql
   psql -U postgres -d uctoo -f sql/incremental/20261201_config_repair_editable_status.sql
   ```
   `20261130` 执行后跑一次 `loaddbinfo`。若含中文注释的脚本在 psql 下报 UTF8 编码错，先剥离 `--` 注释行再提交纯 SQL。

2. **更新 `.env`（4 个新键，否则维持默认 3600 秒）**
   ```env
   CHANNEL_PROBE_INTERVAL_SEC=3600
   CHANNEL_PROBE_FAIL_THRESHOLD=3
   CHANNEL_PROBE_FAIL_WINDOW_SEC=7200
   CHANNEL_PROBE_HISTORY_THROTTLE_SEC=60
   ```
   想恢复旧频率只需把第一项设 `60`。注意 P3 开关 `AGENT_PERMISSION_INTERSECTION_ENFORCE=false` 读的是**进程环境**，改完必须重启 runtime 才生效。

3. **重编 runtime（关键：改动覆盖全部四条主线）**
   ```bash
   cd apps/agentskills-runtime && cjpm build
   ```
   不重编就带不上 f_orm NULL 修复、`Option<T>` 适配、未登录拦截与探活治理。Windows 下运行中的 exe 被锁，**先停服务再编译**。

4. **前端重装依赖 + 重 build（config/entity 组件改动）**
   ```bash
   # 必须在仓库根执行（根 preinstall 用 only-allow pnpm）
   pnpm install
   pnpm --filter ./apps/web-admin build
   ```
   不改 `VITE_API_CONTRACT_CHECK` 时契约自检保持关闭；需要开发期诊断才显式设 `true`。

5. **PC 客户端**：`pnpm build:pc` 出包（`.npmrc` 的 `shamefully-hoist=true` 勿删）。`env-generator.ts` 已同步 4 个探活键，覆盖安装前先 `taskkill /F` 停旧进程。

### 向后兼容

- 旧 `plugin.yaml`（无 `uniqueDeps`）：沿用 0.0.31 自动兜底，打包不报错。
- P3 默认 shadow（`enforce=false`）：升级后行为与 0.0.31 一致，不会产生新的能力交集拒绝；`40301` 既有 RBAC 拒绝语义未变。
- 通用 CRUD 端点不受 f_orm 修复影响（走 PO 映射路径，按映射元数据判可空，本来就安全）。
- 未登录拦截只作用于 web 聊天 3 参构造路径，MCP / AIP 互联不受影响。

---

## 下载

### Windows x64
- 文件: `agentskills-runtime-win-x64.tar.gz`
- 构建日期: 2026-12-04
- 包含: 宿主 bin/ 与全部运行时 DLL；沿用 0.0.31 插件轻量化规则

### Linux x64
- 待构建发布

### macOS
- x64 / ARM64：待构建发布

> 实际包体积与校验值以发布目录 `SHA256SUMS` 为准。

---

## 安装使用

```bash
# 主工程编译（人工独立 cmd 执行）
cd apps/agentskills-runtime && cjpm build

# 出包（默认即轻量化瘦身）
cjpm run --skip-build --name magic.scripts.package_release
```

### 配置同步排障

```bash
# 查看配置同步汇总（f_orm NULL 修复后 config.total 应为真实键数）
curl -H "Authorization: Bearer <token>" \
  http://localhost:3031/api/v1/uctoo/sync/summary

# 查看单个键的同步状态（NULL last_sync_at 的键应返回 200 而非 404）
curl -H "Authorization: Bearer <token>" \
  'http://localhost:3031/api/v1/uctoo/sync/status/config?sourcePath=TOKLENS_API_KEY'

# 测试残留清理
python scripts/tc/tc_runner_ext.py --cleanup
```

### 升级后自查四件事

1. `/sync/summary` 的 `config.total` 与库内 `env_key IS NOT NULL AND deleted_at IS NULL` 行数一致。
2. 未登录点击右下角悬浮聊天：只回确定性登录提示 + 可点链接，日志出现 `login-required short-circuit`、无 MainAgent 运行。
3. 登录后聊天正常；AIP / MCP 互联不受影响。
4. 运行 24 小时后 `llm_channel_health` 新增约 48 行（而非 2,880 行），探活 WARN 日志为 0。

---

## 相关文档

| 文档 | 说明 |
|---|---|
| [system-config-sync-v1 测试报告](../specs/system-config-sync-v1/test-report.md) | §20.7 三缺陷复测、§21 f_orm 修复落地、§22 P3 后回归 |
| [f_orm NULL 值提案](../specs/system-config-sync-v1/f_orm-null-value-proposal.md) | 根因三层、C-1~C-5 方案、§12 上游修复落地（含上游反馈意见） |
| [agent-rbac-delegation-v1 测试报告](../specs/agent-rbac-delegation-v1/test-report.md) | §39 P3 全组改动与验证清单、§42 人工测试手册 |
| [P3 能力交集设计勘误](../specs/agent-rbac-delegation-v1/design.md) | §4.5.1 resource 即 RBAC 权限名 |
| [通道探活频率问题分析](../.codeartsdoer/specs/dynamic-model-channel/problem-analysis-20261129-channel-probe-frequency.md) | §10 实施记录、§11~§12 编译轮修复、四个 env |
| [未登录聊天回归证据](../.codeartsdoer/specs/long-running-task/problem-analysis-chat-regression-20260924.md) | §3.1 原拦截实现与响应体原文 |
| [QueryResultWrap.cj](../libs/fountain/f_orm/src/wrap/QueryResultWrap.cj) | f_orm NULL 修复落点（14 个 nullable 分支） |
| [WebMCPProtocol.cj](../src/app/services/webmcp/WebMCPProtocol.cj) | 未登录拦截 `buildLoginRequiredResponse()` 落点 |

---

## 已知问题

- **P3 闸口未开**：`AGENT_PERMISSION_INTERSECTION_ENFORCE=false`（shadow）。还需一周 shadow 观察（`denied_by=intersection` 占比 < 5%）、E1~E4 enforce 越权实测、P0/P1/P2 浏览器回归后才能开闸。人工测试手册见 `agent-rbac-delegation-v1/test-report.md §42`。
- **P1 全量闸口未开**：AC-P1-2 旧 token 兼容 / AC-P1-4 能力解析仍待补测。
- **F-5 组织成员接口 500**：`CompanyDAO.findOrgMembers` 引用 `u.nickname`，实际列是 `name`。该 SQL 自 2026-10-13 就如此，属既有缺陷，非本版回归。
- **TC-C4 允许降级**：reload 成功但取 fallback 值，规格允许，与上一轮同因。
- **上游 C-2 未实现**：`mapList()` 逐行容错 / 行号定位 / `mapListLenient`，一行坏整批抛的风险在上游仍存在；本版 A 方案 `coalesce` 兜底保留。
- **`applyOutcome` 纯周期摘除口径**：阈值 3 + 窗口 2 小时 ⇒ 窗口内周期探活最多贡献 2 次失败，**纯周期路径永远凑不满阈值**，`status` 不会自动翻 `degraded`；摘除至少需要一次真实调用失败（刻意设计，防网络抖动误摘）。用户面指示灯按 `health.ok` 判，仍会变红。想让纯周期独立摘除可设 `CHANNEL_PROBE_FAIL_WINDOW_SEC=10800`，无需改代码。
- **T042-D 未做**：历史表当前仍是"成功必记 + 失败按 60s 节流"，未改成"只在失败/状态变化时落库"。
- **`ChannelRegistry` 2 秒轮询未治理**：日均 43,200 次 SELECT，比探活开销更大，独立排期（T042-H）。
- **会话永不过期 / 日志无滚动 / stdx OpenSSL DLL 硬编码**：沿用 0.0.31 已知问题。
- **本版改动尚未同步开源快照仓**：`D:/UCT/products/uctoo` 仍是 9~10 月旧版。正式对外发布前按发布链整体合并，不做单文件同步。

---

## 贡献者

感谢以下贡献者对本版本的贡献：
- UCToo Team
- OpenCangjie 开源社区（fountain / f_orm 上游 issue #63 修复）
- OpenTiny 开源社区（TinyRobot / next-remoter / genui-sdk）
- cordis-cj 开源项目（ystyle）
- 反馈 aibuilder 红叉、未登录聊天、探活频率过高问题的社区开发者

---

## 支持

如有问题，请通过以下方式获取帮助：
- AtomGit Issues: https://atomgit.com/uctoo/agentskills-runtime/issues
- 技术支持: support@uctoo.com
- 文档: https://atomgit.com/uctoo/agentskills-runtime/tree/main/docs

---

## 下一版本计划

- **P1 / P3 闸口开启**：补 AC-P1-2 / AC-P1-4，完成一周 shadow 观察与 E1~E4 越权实测，按 `denied_by=intersection` 占比 < 5% 的判据开闸。
- **T042-D / T042-H**：health 历史表只在失败或状态变化时落库；压掉 `ChannelRegistry` 2 秒全表轮询。
- **上游 C-2 跟进**：推动 `mapList()` 逐行容错与行号定位，消除"一行坏整批抛"。
- **F-5 既有缺陷修复**：`CompanyDAO.findOrgMembers` 的 `u.nickname` → `u.name`。
- **会话过期与日志滚动**产品化。
- **TEC-AGI-AI4S 系列工程**（计算桥 / 实验账本 / 精简验证 / 研究技能）从设计转入编码与赛前演示。

---

**完整变更日志**: 查看 [CHANGELOG.md](../CHANGELOG.md)
