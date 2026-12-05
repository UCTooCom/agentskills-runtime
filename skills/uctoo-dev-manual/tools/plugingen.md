# plugingen 使用手册

## 概述

`plugingen` 是 agentskills-runtime 的插件生成器，与 `crudgen` 同构的确定性插件生成工具，生成插件到 `skills/{name}/`。**默认生成 L3 进程隔离轨（process）插件**（独立 cjpm executable 工程）；需退回宿主内嵌 sync 轨时显式加 `--mode sync`。sync 内嵌轨从 `db_info` 读表结构，process 轨则以表名作为运行时参数（不读 db_info 列结构，以 TODO 占位）。

**多表与累积能力（sync 内嵌轨 + L3 进程隔离轨均已支持）**：支持「一次生成多张表」「同名插件分多次累积追加新表」「同名同表只覆盖 `AutoCreateCode` 保护区（保留二次开发）」三项特性，行为特性与 `crudgen` 的「保护区 / 多表 / 幂等追加」保持一致。两条轨的多表实现范式一致（表名作为运行时参数），但产物结构不同。

**源码位置**：`src/plugin/tools/plugingen/plugingen.cj`、`src/plugin/tools/plugingen/PluginGenerator.cj`（sync 轨）、`src/plugin/tools/plugingen/CrudPluginGenerator.cj`（L3 process 轨）

## 用法

`plugingen` 是宿主工程内的 cjpm 可运行包（包名 `magic.plugin.tools.plugingen`），
**不能作为独立可执行文件直接调用**，必须通过 `cjpm run --skip-build --name <完整包名> --run-args "<参数>"` 运行
（与 loaddbinfo / crudgen / crudweb 的调用方式一致，见 `docs/uctoo-v4/uctoo-v4-module-development.md` 第 8 节）。

```bash
# 表驱动（单表）：从 db_info 读表结构，生成五层 CRUD 插件
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --db <数据库名> --table <表名>"

# 表驱动（多表）：一次生成多张表，逗号分隔
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --db <数据库名> --tables <表1>,<表2>,<表3>"

# 累积追加：同名插件、不同表名，再次运行只新增这些表的 CRUD，公共产物追加新表（不覆盖旧表）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --db <数据库名> --tables <新表1>,<新表2>"

# 覆盖保护区：同名插件、相同表名，再次运行只覆盖该表各层 AutoCreateCode 区域，二开保留
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --db <数据库名> --table <已生成表名>"

# 空白骨架：仅生成 SKILL.md + plugin.yaml + 包占位 + 插件入口
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --blank"

# L3 进程隔离轨（空白骨架，不带表）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --mode process"

# L3 进程隔离轨 + 表驱动：生成完整 CRUD 进程插件（支持多表；对标 codelabs / long-running-task）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --db <数据库名> --table <表名> --mode process"
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name <插件名> --db <数据库名> --tables <表1>,<表2> --mode process"
```

## 选项

| 选项 | 说明 |
|------|------|
| `--name <插件名>` | 插件唯一名（小写字母/数字/下划线；连字符自动转下划线） |
| `--db <数据库名>` | 表驱动模式：数据库名（读 db_info 表结构） |
| `--table <表名>` | 表驱动模式：单张表名（与 `--tables` 二选一，优先级低于 `--tables`） |
| `--tables <表名列表>` | 表驱动模式：逗号分隔的多张表名（多表生成与累积；sync 与 process 两轨均支持；与 `--table` 二者至少其一，优先级高于 `--table`） |
| `--mode <轨>` | 加载轨：process（缺省）/ sync / dylib |
| `--blank` | 生成空白插件骨架（跳过表结构） |
| `--contract` / `--contract-only` | 数据契约骨架（§14.1）；同样接受 `--table` / `--tables` 多表（仅 sync 轨） |
| `--help, -h` | 显示帮助信息 |

> 参数解析：`resolveTableList(tableName, tablesRaw)` 在同时给定 `--tables` 与 `--table` 时以 `--tables` 为准；仅给定 `--table` 时退化为单表列表。表驱动模式要求 `--db` 与「`--table` 或 `--tables`」同时具备，否则报错引导使用 `--blank`。
> **L3 process 轨**：同时支持 `--table` 与 `--tables`（多表累积）。若只给 `--db` 而未给表名，会显式报错提示补充，不再静默生成空白插件。

## 示例

```bash
# 生成 L3 进程隔离轨插件（默认，单表；需 --mode sync 退回内嵌轨）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name entity --db uctoo --table entity"

# 生成内嵌 sync 轨插件（显式 --mode sync）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name entity --db uctoo --table entity --mode sync"

# 一次生成多表（同一插件聚合多张表）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name github --db uctoo --tables repository,branch,commit,repository_file"

# 同名插件累积追加新表（公共产物自动合并，旧表信息保留）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name github --db uctoo --tables issue,pull_request"

# 同名同表重生成（仅刷新 AutoCreateCode 保护区，二开与公共产物表清单不变）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name github --db uctoo --table repository"

# 生成空白进程插件骨架
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name mytool --mode process"

# 生成完整 CRUD 进程插件（对标 codelabs，单表）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name codelabs --db uctoo --table codelabs --mode process"

# L3 进程轨多表：一次生成多张表的 CRUD 进程插件（表名运行时参数共用一个 handlers.cj）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args "--name lrtdemo --db uctoo --tables alpha,beta --mode process"
```

## 三轨架构

| 轨道 | mode | 编译图归属 | 加载机制 | 适用场景 |
|------|------|------------|----------|----------|
| 内嵌轨 | sync | 宿主 magic 包 | build-sync 同步到 `src/plugins/{name}/` | 开发期增量编译（**支持多表累积**） |
| L2 动态库轨 | dylib | 独立 cjpm 包（动态库） | `PackageInfo.load` 热加载 | 预编译动态库 |
| L3 进程隔离轨 | process | 不进宿主编译图（独立 cjpm executable 工程） | `CordisHostManager` stdio 拉起 | 故障隔离、第三方发布（**支持多表累积**） |

> **多表能力适用范围**：sync 内嵌轨与 L3 process 轨**均已支持**「多表一次生成 / 同名追加 / 同名同表保护区覆盖」三项能力。`--mode dylib` 未做多表累积（走单表生成路径）。两轨的多表实现范式一致（表名作为运行时参数），产物结构不同——详见下文「多表生成与累积能力」。

## 多表生成与累积能力

### 三个行为特性（sync 与 L3 process 两轨均适用）

1. **一次生成多表**：`--tables a,b,c` 一次生成 a/b/c 三张表的 CRUD 产物；公共产物（入口/路由、`plugin.yaml`、`SKILL.md`/`README.md`、`cjpm.toml`、workspace member、`plugins.yaml` 条目、权限节点）正确生成并衔接。
2. **同名 + 不同表追加**：再次生成传入相同插件名、不同表名时，新表 CRUD 产物正常生成；公共产物基于「历史表清单 + 本次请求表」去重保序合并后整体重渲——旧表信息与二开保留、新表加入、表名不重复。
3. **同名 + 相同表只覆盖保护区**：再次生成传入相同插件名、相同表名时，只覆盖各层（sync 的 `PO/DAO/Service/Controller/Route`；process 的 `handlers.cj`）`//#region AutoCreateCode ... //#endregion AutoCreateCode` 区间内的自动生成内容，区间外的二次开发保留；公共产物中的表清单不变（不含重复项）。

### 实现机制

- **表清单还原**：两轨均从生成物中解析以 `// table: <表名>` 标记的注释行，还原该插件已生成的全部历史表清单（避免对表名做逆 PascalCase 推导带来的歧义）。sync 轨解析聚合路由 `src/{PascalName}Route.cj`，process 轨解析 `src/{ClassName}Handlers.cj` 的 `TABLES` 常量区。
- **去重保序合并**：`mergeTableList(existing, requested)` 保持历史表顺序在前、本次新表追加在后，整体去重。
- **保护区机制**：均走 `TemplateEngine.updateFile` 仅替换 `AutoCreateCode` 区间内容，区间外（含文件头尾与二次开发）原样保留。
- **sync 轨的聚合入口 / 路由**：宿主 `PluginHostManager.loadSingle` 每插件条目仅反射实例化单一 `entry.className`、仅登记单一 `routeClass`（`PluginRouteScanner.scanAndRegister` 只遍历 `routeClassNames()`）。因此同名多表插件**必须**产出「聚合入口 Plugin + 聚合路由 Route」（name-based，循环装配/注册所有表的 PO/Service/Controller/Route）。公共产物 `plugins.yaml` 条目在重名时整体替换为聚合类（保留原 `order`），不会新增重复条目。
- **L3 process 轨的运行时参数化**（对齐已验证的 `long-running-task` 插件）：多表共用一个 `handlers.cj`——
  - `TABLES: Array<String>` 常量列出全部表，每行带 `// table:` 标记；
  - `getWritableColumns(table)` 按表返回可写列白名单；
  - 各 handler 接收 `table: String` **运行时参数**，不把表名写死；
  - `plugin.yaml` 的 `tableWhitelist` 列出全部表，`routes` 按表逐组 6 条，**basePath 用表名**（`/api/v1/uctoo/{表名}/...`）——插件名唯一，多表必须靠表名区分路径段。

### 与 crudgen 的一致性

本次改造对齐 `src/app/tools/crudgen` 已有的「保护区 + 多表 + 幂等追加」行为：公共产物逐表幂等追加；各层二次开发通过 `AutoCreateCode` 区域隔离，重新生成不丢失。

## 生成产物（sync 内嵌轨，支持多表）

生成目录：`skills/{name}/`

| 文件 | 职责 |
|------|------|
| `src/pkg.cj` | 包声明 `package skill_{name}` |
| `src/{PascalName}Plugin.cj` | 聚合入口 Plugin（`@PluginAnnotation`，onLoad 循环装配所有表 Service 并接线 Controller，带 AutoCreateCode 保护区） |
| `src/{PascalName}Route.cj` | 聚合路由 Route（`@ModuleRouteAnnotation`，register 循环注册所有表路由；含 `// table:` 标记行，带 AutoCreateCode 保护区） |
| `src/{TableName}PO.cj` | 逐表 Model 层（含 AutoCreateCode 保护区） |
| `src/{TableName}DAO.cj` | 逐表 DAO 层 |
| `src/{TableName}Service.cj` | 逐表 Service 层 |
| `src/{TableName}Controller.cj` | 逐表 Controller 层（含 `wiredService` 接线点） |
| `src/{TableName}Route.cj` | 逐表 Route 层 |
| `plugin.yaml` | 聚合 V4 API 路由（entry = 聚合 Plugin；tableWhitelist / tables 为合并表清单；routes 为各表 Route） |
| `SKILL.md` | 聚合技能说明（多表能力、服务调用类名 `<Pascal表名>Service`） |
| `cjpm.toml` | 独立 cjpm 包配置（workspace 成员模式，幂等覆盖） |

> 命名约定：`{PascalName}` 为插件名 Pascal 化（如 `github` → `Github`）；`{TableName}` 为表名 Pascal 化（如 `repository_file` → `RepositoryFile`）。
> 权限节点：`generatePermissionNodes` 按表幂等生成 `database → database.{dbName} → database.{dbName}.{tableName}` 三级菜单节点与 i18 数据，已存在节点跳过。

## 生成产物（L3 进程隔离轨，支持多表）

生成目录：`skills/{name}/`（独立 cjpm executable 工程）

| 文件 | 职责 |
|------|------|
| `plugin.yaml` | V4 API 路由 + `tableWhitelist`（全部表）；按表逐组 6 条路由，basePath `/api/v1/uctoo/{表名}` |
| `cjpm.toml` | 独立 executable 工程配置（`--dy-std -Woff all`） |
| `src/main.cj` | `PluginRuntime.run` 显式入口 |
| `src/{ClassName}Handlers.cj` | 完整 CRUD handler 框架（多表共用；`TABLES` 常量 + `getWritableColumns(table)` + handler 收 `table: String` 运行时参数；带 AutoCreateCode 保护区） |
| `src/effects.cj` | `ctx.effect` 可逆效果注册框架 |
| `README.md` | 第三方开发者手册（列出全部表与各表端点） |

每张表 6 条 V4 CRUD 路由：
- `GET /:limit/:page`：分页列表，返回 `{表名}s`（表名+s 复数，运行时插值）
- `GET /:id`：单条查询
- `POST /add`：创建
- `POST /edit`：更新（含批量/恢复）
- `POST /del`：删除（含批量/硬删）
- `POST /empty-recycle-bin`：清空回收站

> ⚠️ `getWritableColumns(table)` 默认只含 `["creator", "deleted_at"]`（进程轨不连 DB，无法自动读 `db_info`），**需按各表实际字段补全**，否则 insert/update 会写不进业务字段。
> ⚠️ 多表下 `handlers.cj` 走 AutoCreateCode 保护区：重新生成只覆盖该区间，二次开发请写在 `//#endregion AutoCreateCode` 之后。

## CrudPluginGenerator（表驱动 CRUD 进程插件生成器，L3 process 轨）

`CrudPluginGenerator` 是 plugingen 的 L3 进程轨生成器组件，可从数据库结构生成完整 CRUD 进程插件：

- 输入：数据库名 + 表名清单（`Array<String>`，支持多张）
- 输出：完整插件目录（`plugin.yaml` + `cjpm.toml` + `main.cj` + `handlers.cj` + `effects.cj` + `README.md`）
- 多表范式：对标已验证的 `long-running-task` L3 插件（表名作为运行时参数、多表共用一个 `handlers.cj`）
- 对标：已验证通过的 `codelabs`（单表）、`long-running-task`（2 表 + 自定义路由）插件参考实现
- **多表累积**：支持。`--mode process --db <库> --tables a,b` 一次生成多表；同名插件分多次生成会累积合并表清单（`tableWhitelist` / `routes` / `TABLES` 均自动扩展且不重复）；同名同表重生成只覆盖 `handlers.cj` 的 AutoCreateCode 保护区

## 前置条件

1. 已执行 `cjpm run --skip-build --name magic.app.tools.loaddbinfo --run-args "--db <数据库名>"` 加载表结构到 `db_info` 表
2. `.env` 文件已配置 `orm_*` 数据源

## 与 crudgen 的关系

- **crudgen**：生成宿主 CRUD 模块到 `src/app/`（存量轨，crudgen 生成 + 追加 `AutoRouteConfig.cj`）
- **plugingen**：生成插件到 `skills/{name}/`（插件轨，不触碰 `AutoRouteConfig.cj`）

两条并行通道，模板独立演进，互不依赖。plugingen 的多表/保护区/幂等追加行为以 crudgen 为基准保持一致。

## 插件轻量化与 uniqueDeps 占位

从 v0.0.31 起，`plugingen` 在生成的 `plugin.yaml` header 区（保护区外，AutoCreateCode 之前）追加一行占位：

```yaml
name: my_plugin
version: 1.0.0
mode: process
command: ./skills/my_plugin/target/release/bin/skill_my_plugin.exe
enabled: true
order: 10
autoRestart: true
# TODO: 独有依赖仓颉包名（宿主 bin/ 已含的依赖不必列出），如 ["my_sdk"]
uniqueDeps: []
#region AutoCreateCode
description: ...
routes: ...
#endregion AutoCreateCode
```

**为什么放在 header 区（保护区外）**：`plugingen` 每次重生成会刷新 `#region / #endregion` 之间的表清单、路由等自动维护项；开发者二开区（保护区外）写入的值不应被覆盖。`uniqueDeps` 正是开发者二开字段——填写一次后，后续重生成不会重置它。

**打包期由 `package_release` 消费**：见 [插件轻量化方案（已实现）](../specs/plugin-lightweight-plan.md) 的"独有依赖处理"章节。打包脚本 `handleUniqueDepsForSkill` 会把声明项与宿主 `bin/` 的 DLL 集合比对：

- 宿主已有 → `[LW-OK]`（不随包）
- 宿主没有 → 从 `libs/{dep}` 或 `{dep}@org` 取 DLL，复制到技能目录两处副本（`[LW-COPY]`）
- 未声明但构建产物里宿主没有 → 自动兜底随包 `[LW-AUTO]` + `[LW-HINT]` 提示补登（fail-safe，避免发布缺库包）

**向后兼容**：旧插件（没有 `uniqueDeps` 字段）全部走自动兜底路径，打包不报错。
