# f_orm `toMap()` / `mapList()` 的 NULL 取值问题 —— 提案与咨询

> **致**：fountain 上游维护者（`Cangjie-SIG/fountain` / `Cangjie-TPC/fountain`，f_orm 作者 吴京润）
> **自**：UCToo `agentskills-runtime` 项目组（`atomgit.com/opencyclangjie/uctoo-nightly`）
> **日期**：2026-12-03（**2026-12-03 17:45 后追加 §12：上游已修复，我们已同步落地**）
> **性质**：对外技术提案（提交给上游 fountain 维护者），**内部立项材料**，随附我们的复现证据。
> **发布范围**：本文件含我方内部表名 / 接口路径 / 缺陷编号等上下文，**不随开源快照仓（`products/uctoo`）发布**；
> 对外提交时请按需裁剪 §2、§5.2、§11.3 中的内部标识。
> **关联**：本文是 `uctoo` 内部规格 `specs/system-config-sync-v1` 第 4 个缺陷的**治本方案（C 方案）**立项材料。
> 文中所有代码坐标均以 **本项目 vendored 的 fountain 快照**为准（`apps/agentskills-runtime/libs/fountain/`），
> 并已与 **上游 master（2026-12-03 在线核对）**逐行比对，结论一致（见 §11.1）。
> **状态**：§1~§11 是我们发给上游的**原始提案**（问题描述 + 8 个问题）；
> **§12 是后续追加的续篇** —— 上游已用 commit `9e3dc502` 修复，我们已同步落地并完成适配，
> §12.6 反馈了 3 点补充意见（C-2 仍待跟进、breaking change 需在 CHANGELOG 标注、驱动侧 nullable 恒 true 的影响）。

---

## 0. 一句话

`f_orm` 的 `toMap()` 把「这一列是不是可空」的决定权交给了**驱动上报的 `ColumnInfo.typeName` 字符串**，
而现实中所有真实驱动上报的都是 JDBC 风格的非可空名（`DateTime` / `Int32` / `Bool` …），
于是 f_orm 误判「该列非空」并调用会抛异常的 `get<T>()` ⇒ **结果集里只要有一行该列为 NULL，整个 `mapList()` 批次全部作废**。
我们已在调用侧用 `coalesce` 兜底绕过，但这是**每个使用者的责任**，希望在上游层面根治。

---

## 1. 我们是谁、要什么

**使用者身份**：`uctoo` 是一个用 fountain 搭建的医疗/企业级后端（`agentskills-runtime`），
`f_orm` 的 `mapList()` / `firstToMap()`「无类型映射」路径是我们的**主要原生 SQL 通道**
（配置表投影、审计流水、状态汇总都走它）。

**我们要什么**（按优先级）：

1. **先问清楚**：想理解作者在 `toMap()` 上「按 typeName 选 `get` / `getOrNull`」这个设计**背后的考虑**——
   是不是有意要求驱动上报 `SqlNullable*` / `Option<T>` 这类可空变体名？还是有别的约定我们没看到？
2. **若这是疏漏**：希望提供一次**向后兼容**的修法（§7 的 C-1 + C-2），
   让「列值可能为 NULL」不再导致整批查询失败。
3. **顺带反馈两个相邻问题**：`ColumnInfo.nullable` 被完全忽略（§4.2）、`mapList()` 一行抛整批抛（§3.4）。

**我们愿意承担**：复现用例（可用 `f_mockdb`，不依赖真实数据库）、补丁草案、回归测试、
以及在本项目侧先行落地验证（见 §10）。

---

## 2. 现象与复现

### 2.1 现象

对一张**列可空**的表执行原生 SQL 查询，用 `mapList()` 取回：

```
select env_key, sync_status, last_sync_at from config where deleted_at is null
```

- 若结果集中**任意一行**的 `last_sync_at` 为 SQL NULL ⇒ **整个 `mapList()` 抛异常**，
  连同前面已成功转换的行一起丢失；
- 异常被上层 catch 后，接口只能返回「查不到 / 无数据」，**看起来像"表是空的"**。

我们的真实案例：`config` 表 66 个有效配置行中有 **7 行** `last_sync_at IS NULL`（≈10.6%）
⇒ `/api/v1/uctoo/sync/summary` 的 `config` 统计块**恒为全 0**，
`/api/v1/uctoo/sync/status/config?sourcePath=<任一 NULL 键>` **恒 404**。
现象连续存在了多个版本、且在日志里只留下一行空消息的 `getConfigSummary failed:`，
**排查成本极高**——这是本次提案的直接诱因。

### 2.2 复现 A：真实数据库（PostgreSQL 16）

```sql
-- 建表（列可空，无 NOT NULL 约束）
create table t_repro (id int primary key, note text, ts timestamptz);
insert into t_repro (id, note, ts) values (1, 'a', now()), (2, 'b', null);
```

```cangjie
// 任何走 mapList() 的查询，只要命中第 2 行就会整批失败
executor.setSql('select id, note, ts from t_repro').mapList()
// => 抛异常：一行坏 ⇒ 整批抛（前面已读的行全部丢弃）
```

### 2.3 复现 B：免数据库（`f_mockdb`，建议上游用这个做回归）

`f_mockdb` 允许直接注入列信息与行数据，能在**不连任何数据库**的前提下复现同一现象：

```cangjie
MOCKDB.addQueryResultColumnInfo(name: "ts", nullable: true, typeName: "DateTime")
MOCKDB.addQueryResultRow([None<DateTime>])       // 该行该列为 NULL
executor.setSql('select ts from t').mapList()      // => 同样抛异常
```

> 注意这里的讽刺之处：**mockdb 已经如实上报了 `nullable: true`**，
> 而 `f_orm` 的 `toMap()` **完全不看 `nullable`**（§4.2）。
> 换句话说：**驱动该做的都做了，是 f_orm 没读。**

### 2.4 现象的「静默性」

这是我们认为**最需要上游重视**的一点：失败不是「取不到这一列」，而是**整批查询无声作废**。
上层拿到的是空列表 / `None`，业务上表现为"数据不存在"，而不是"数据读取失败"——
真实案例里，`/sync/summary` 的配置统计因此**恒为 0**，而接口返回 HTTP 200。

---

## 3. 根因：三层拆解

### 3.1 第一层 · 协议事实：**列级可空性不在 PostgreSQL 协议里**

PostgreSQL 前端/后端协议 3.0 中：

| 消息 | 携带的信息 | 是否含"列是否可空" |
|---|---|---|
| `RowDescription` | 列名、列 OID、类型长度、类型修饰符、格式码 | **不含**（列级 NOT NULL 约束属于表结构元数据，不在协议里） |
| `DataRow` | 每列的字节值 + **行级 NULL 位图**（bit mask） | **含行级**（"本行的第 k 列是不是 NULL"） |

⇒ **列级可空性在协议层不可得**；**行级是否为 NULL 可得**。
这决定了任何"按列判断可空"的方案都不可靠，而"按行判断"才是唯一正确的信息来源。

### 3.2 第二层 · 驱动层：**取值完全正确，但类型名不携带可空信息**

我们用的驱动是 `pgsql-driver`（`https://gitcode.com/aibrary/pgsql-driver.git`，Apache-2.0，
独立实现 `std.database.sql` 接口）。

**取值层 —— 完全正确，无需改动**（`libs/pgsql-driver/src/resultset.cj:65-82`）：

```cangjie
public func get<T>(index: Int64): T {
    let raw = rawAt(index)
    match (raw) {
        case Some(text) => return decodeColumn<T>(text, oids[index])
        case None => throw SqlException("column ${index} is SQL NULL; use getOrNull<T> instead")
    }
}

public func getOrNull<T>(index: Int64): ?T {
    let raw = rawAt(index)
    match (raw) {
        case Some(text) => return Some(decodeColumn<T>(text, oids[index]))
        case None => return None
    }
}
```

⇒ 驱动**严格遵守 `std.database.sql` 契约**：NULL 时 `getOrNull` 返回 `None`、`get` 抛异常并提示改用 `getOrNull`。
**这一层是我们的排查过程中最后一个「看起来可疑」的地方，但它是清白的。**

**元数据层 —— 可空信息缺失**（`libs/pgsql-driver/src/value.cj:107-147`）：

```cangjie
/**
 * 是否允许 NULL。RowDescription 不携带非空约束信息，故统一返回 true。
 */
public prop nullable: Bool {
    get() { true }
}

public func cangjieTypeName(oid: Int32): String {
    if (oid == OID_BOOL) { return "Bool" }
    else if (oid == OID_INT4) { return "Int32" }
    ...
    else if (oid == OID_TIMESTAMP || oid == OID_TIMESTAMPTZ) { return "DateTime" }
    ...
    return "pg_oid_${oid}"
}
```

⇒ 驱动上报的 `typeName` 是 **JDBC 风格的非可空变体名**（`DateTime` / `Int32` / `Bool` / `String` …），
**不带任何可空标记**；`nullable` 因为协议限制**恒为 `true`**（"可能为 NULL"，而不是"确实可空"）。

### 3.3 第三层 · f_orm 层：**`toMap()` 靠 typeName 字符串选访问器**

`libs/fountain/f_orm/src/wrap/QueryResultWrap.cj`：

```cangjie
// :41-43  —— 「非空访问器」的语义：NULL 即抛
public func get<T>(index: Int64): T {
    getOrNull<T>(index).getOrThrow()
}

// :44-     —— 「可空访问器」：内部用 result.getOrNull<T>(i)，值以 Option<T> 缓存
public func getOrNull<T>(index: Int64): ?T { ... }

// :966-1000 —— toMap()：按 columnInfos[index].typeName 选访问器
public func toMap(): HashMap<String, Any> {
    let map = HashMap<String, Any>()
    for ((column, index) in columnInfoMap) {
        map[column] = match(columnInfos[index].typeName) {
            case 'SqlChar' | 'SqlVarchar' | 'String' | 'Rune' => get<String>(index)              // ← 抛
            case 'SqlNullableChar' | 'SqlNullableVarchar' | 'Option<String>' | '?String' | ... =>
                getOrNull<String>(index)                                                        // ← 安全
            ...
            case 'SqlDate' | 'SqlTime' | 'SqlTimeTz' | 'SqlTimestamp' | 'DateTime' => get<DateTime>(index)  // ← 抛
            case 'SqlNullableDate' | 'SqlNullableTime' | 'SqlNullableTimeTz' | 'SqlNullableTimestamp' |
                 '?DateTime' | 'Option<DateTime>' => getOrNull<DateTime>(index)                    // ← 安全
            ...
            case _ => throw SqlException("Unsupported typeName ${columnInfos[index].typeName}")
        }
    }
    map
}
```

⇒ **f_orm 的设计意图是清楚的**：只要驱动上报 `'SqlNullableTimestamp'` / `'Option<DateTime>'` 这类**可空变体名**，
`toMap()` 就会走 `getOrNull`，NULL 安全。
⇒ **问题出在契约错位**：真实驱动上报的是 `'DateTime'`（JDBC 风格），f_orm 于是判定"这列非空"，
调用 `get<DateTime>()` → `getOrNull(...).getOrThrow()` → **NULL 时抛**。

> 上游 master 2026-12-03 在线核对：`toMap()` 的这两个分支**逐字未变**（见 §11.1），
> 说明这不是我们 vendored 快照的旧版本问题，而是**上游当前状态**。

### 3.4 放大器 · f_orm 的 `mapList()`：一行坏 ⇒ 整批抛

`libs/fountain/f_orm/src/SqlExecutor.cj:524-532`：

```cangjie
public func mapList(): ArrayList<HashMap<String, Any>> {
    execute<ArrayList<HashMap<String, Any>>> {result =>
        let list = ArrayList<HashMap<String, Any>>()
        while (result.next()) {
            list.add(result.toMap())     // ← 逐行转换；任一行抛 ⇒ 整个批次作废
        }
        list
    }
}
```

⇒ 单行的一个 NULL 字段 ⇒ 整批结果丢失 ⇒ 上层只看到"空"。
**`firstToMap()`（`:499`）走同一条 `toMap()` 路径，同样受影响。**

### 3.5 因果链（一张图）

```
PostgreSQL 表列可空（7/66 行为 NULL）
        │
        ▼  RowDescription 不含列级可空约束（协议事实，§3.1）
pgsql-driver  ColumnInfo.typeName = "DateTime"（非可空变体名，§3.2）
        │      ColumnInfo.nullable = true（恒定，协议拿不到真值）
        ▼
f_orm  toMap()  命中 case 'DateTime' ⇒ 调 get<DateTime>(index)（§3.3）
        │      get<T>() = getOrNull<T>().getOrThrow()  ⇒  NULL ⇒ 抛异常
        ▼
f_orm  mapList()  while 循环内任一行抛 ⇒ 整批作废（§3.4）
        │
        ▼
业务侧  统计恒为 0 / 单键查询恒 404 / HTTP 200 + 空数据（§2.4）
```

---

## 4. 为什么 f_orm 现有的「可空类型名」分支救不了

我们最初以为"只要驱动报 `'Option<DateTime>'` 就好了"，但核查后发现这条路在现实中走不通：

### 4.1 `SqlNullable*` / `Option<T>` 分支在真实生态里是**死分支**

- 全仓检索：`SqlNullable*` 与 `'Option<X>'` / `'?X'` 这些可空类型名**只出现在 `QueryResultWrap.cj` 的 `toMap()` 里**，
  f_orm 自身**没有任何其它代码**消费它们；
- 而真实驱动（`pgsql-driver` / `postgres-driver` / `mariadb-driver` / `opengauss-driver` …）上报的是
  `DateTime` / `Int32` / `Bool` / `String` 这类**标准 SQL/JDBC 风格名**——
  上游 `f_orm/README.md` 本身就逐个列出了这些驱动的行为差异，说明它们是**在用的、真实的**驱动。

⇒ 结论：**`toMap()` 里那套可空类型名分支，在真实世界里几乎不可能被命中**。

### 4.2 `ColumnInfo.nullable` 被 f_orm 完全忽略

- `ColumnInfo.nullable` 是 `std.database.sql` 标准接口的一部分，**驱动已经如实上报**
  （我们的驱动上报 `true`，mockdb 允许测试精确指定 `true/false`）；
- 而 f_orm 全仓**只有一处**读 `.nullable`，且那一处读的是 `DataType.nullable`（**PO 映射元数据**，
  来自 `@ORMField` 等声明），**与驱动的 `ColumnInfo.nullable` 无关**：
  `libs/fountain/f_orm/src/QueryMapper.cj:85` → `if(dataType.nullable){ ... convertNullable ... }`。
- ⇒ **驱动明明报了"这列可能是 NULL"，f_orm 却去读 typeName 字符串猜。**

### 4.3 f_orm 自身测试**零覆盖**

`f_orm` 全部测试文件（`src/*_test.cj`、`src/orm_test/*`）中 **`mapList` / `toMap` 命中数为 0**——
既没有 `toMap()` 的行为测试，更没有 NULL 场景的回归保护。
⇒ 这解释了为什么该问题能在上游长期存活：**没有测试会红。**

### 4.4 f_orm 内部存在**两套不一致的 NULL 语义**

| 通道 | 可空性来源 | NULL 时的行为 |
|---|---|---|
| **PO 映射**（`list<T>()` / `first<T>()`） | **映射元数据**（`DataType.nullable`，由 PO 声明） | `convertNullable` ⇒ `None` ⇒ 不赋值 / 赋默认值，**安全** |
| **原生 SQL**（`mapList()` / `firstToMap()`） | **驱动上报的 `typeName` 字符串** | `get<T>()` 抛 ⇒ **整批作废** |

⇒ 同一个表、同一个列、同一个结果集，**走 PO 路径安全，走原生 SQL 路径炸**——
这在框架内部是不自洽的。

---

## 5. 影响面评估

### 5.1 生态层面

- 上游 `f_orm/README.md` 明确列出 `pgsql-driver` / `postgres-driver` / `mariadb-driver` /
  `opengauss-driver` / `mysqlclient-ffi` 等**多个第三方驱动**，
  并且**所有真实驱动都报 JDBC 风格类型名** ⇒ **凡使用 `mapList()` 且结果集含可空列的场景，都会命中**；
- 越是"用原生 SQL 查报表 / 汇总 / 宽表"的用法，越容易踩到；
- 且**失败是静默的**：HTTP 200 + 空数据，业务侧几乎无法察觉。

### 5.2 我们项目内的调用点（同一模式，共 5 处）

| 文件 | 说明 | 现状 |
|---|---|---|
| `src/app/services/sync/status/ConfigSyncStatus.cj` | 状态汇总 / 单键三态 | **本次踩坑点**，已用 `coalesce` + 单行聚合绕过 |
| `src/app/services/sync/status/../../uctoo/ConfigWriteMetadata.cj` | 写后元数据回读 | 已 `coalesce` 兜底 |
| `src/app/services/sync/status/../../uctoo/ConfigWriteValueGuard.cj` | 空值守卫回读 | 已 `coalesce` 兜底 |
| `src/app/services/sync/status/../../uctoo/ConfigProjectionWriter.cj` | 投影写入回读 | 已 `coalesce` 兜底 |
| `src/app/dao/uctoo/CompanyDAO.cj` | 组织成员查询 | 已 `coalesce` 兜底（另有独立问题：查询了表中不存在的 `u.nickname` 列） |

> 我们的 `src/` 下**全部 5 处 `mapList()` 调用**都因为这个坑而被迫写上 `coalesce`。
> **每一处都是一笔「防御性代码税」**——而写的人并不知道为什么要写（新人极可能漏写一处）。

### 5.3 失效模式的严重性

| 场景 | 后果 |
|---|---|
| 单键查询 | 404（看起来"键不存在"） |
| 汇总/统计 | 恒为 0（看起来"没有数据"） |
| 分页列表 | 整页丢失 |
| 批量写后回读校验 | 回读抛异常 ⇒ **可能被误判为"写入失败"** |
| 写后回读抛异常但被 catch 吞掉 | **静默数据不一致**（最危险） |

---

## 6. 我们已做的临时方案（调用侧兜底，仅为自保，不是治本）

在 `ConfigSyncStatus` 两条 SQL 上（`src/app/services/sync/status/ConfigSyncStatus.cj`）：

1. **每个可能为 NULL 的列都 `coalesce` 兜底**：
   `coalesce(sync_status,'pending')`、`coalesce(pending_restart,false)`、
   `coalesce(last_sync_at,'epoch'::timestamptz)` …
2. **哨兵 + 标记列还原语义**：
   `coalesce(last_sync_at,'epoch'::timestamptz) as last_sync_at`
   ＋ `(last_sync_at is null) as last_sync_at_absent`
   ⇒ 库侧永不为 NULL（驱动可安全取值），业务侧据标记列把"本来就没有"还原为 `None`，**对外语义不变**；
3. **汇总改为单行聚合**（`count(*) filter (where …)`），既消除 NULL 影响，也把内存搬运从 O(行数) 降到 O(1)。

> 这套写法有效，但它是**每个调用者的责任**。我们在自己的代码里把它写成了铁律：
> **「凡走 `mapList()` 的原生 SQL，每个可能为 NULL 的列都必须 `coalesce` 兜底」**。
> 我们认为**框架不应该把「记得给每一列加 coalesce」这种义务推给每个使用者**——
> 尤其在有 PO 映射这条天然安全的路径并存的情况下。

---

## 7. 提案：候选形态与取舍

### C-1 ✅ 推荐 · P0 · 向后兼容 · f_orm 侧

**`toMap()` 改为 NULL 安全**：对所有列改用 `getOrNull<T>()` 取值，
**有值则解包为裸值（与今天完全一致），无值则在 map 里放 `None`**。

```cangjie
// 伪补丁：新增私有助手（示意）
private func valueOrNone<T>(index: Int64): Any {
    match (getOrNull<T>(index)) {
        case Some(v) => v              // 与现有行为逐字节一致
        case None => None<T>           // 以前是抛异常
    }
}
```
`toMap()` 中把 `get<T>(index)` 全部换成 `valueOrNone<T>(index)`（`SqlNullable*` / `Option<X>` 分支保持 `getOrNull` 不变）。

**兼容性**：
- **当前能跑通的场景，map 内容逐字节不变**（值都非空 ⇒ `Some(v)` 解包后就是 `v`）；
- **当前会抛的场景，改为在 map 里得到 `None`** ⇒ 不再整批作废；
- 唯一需要调用方适配的：**读可空列时**要能处理 `None`（我们项目里已有 `asText/asBool/asInt32` 这类小助手，改造成本极低）。

**风险**：调用方若对可空列直接 `as Int32` 强转，会从 `ORMException` 变成"类型不匹配"——但**这属于原来就必然失败的路径**，不构成回归。

### C-2 ✅ 推荐 · P0 · f_orm 侧

**`mapList()` / `firstToMap()` 逐行容错**：单行转换失败时，
- 默认：抛出**带行号与列名定位**的汇总异常（现在只有一句"column type: …"），或
- 可选：提供 `mapListLenient()`，跳过坏行并记录到 `Result` 里。

**兼容性**：只增强错误信息，不改成功路径。

### C-3 ⭕ 建议 · P1 · 驱动侧（长期）

让 `ColumnInfo.nullable` 反映**真实**可空性，而不是协议限制下的恒 `true`：
- PostgreSQL 侧可在 `Describe` 之后按 `attrelid + attnum` 查一次 `pg_attribute.attnotnull`（一次查询、批量取列，成本可忽略）；
- 这样 f_orm 就能**按列**精确决定用 `get` 还是 `getOrNull`，并能在 map/PO 里表达"这列本来就可空"。

**兼容性**：`nullable` 的语义从"可能为 NULL"收紧为"确实可空"，属于**信息增强**；
但如果上游有代码依赖"恒 true"，需要提醒（我们检查过 f_orm 自身：`ColumnInfo.nullable` 目前**无人读**，安全）。

### C-4 ⭕ 可选 · 显式可空视图

新增 `toMapNullable(): HashMap<String, Option<Any>>`（或 `mapList(nullable: Bool = false)` 参数），
让愿意显式处理可空性的调用方拿到"类型诚实的"视图；旧 `toMap()` 保持原语义不动。
**兼容性**：纯新增，零风险。

### C-5 ❌ 不推荐 · 破坏性

把 `toMap()` 的 map 值**统一**改成 `Option<T>`（非空列也包一层 `Some`）。
语义最干净，但**所有现存调用方都要改**（我们项目里 5 处，上游生态里未知数量），
对一个框架的次要版本来说代价过高。若未来要统一，路径应是 **C-1/C-4 铺路 → 大版本再切换 + deprecate 周期**。

### 推荐组合

> **P0 = C-1 + C-2**（f_orm 侧，向后兼容，立刻消除"整批作废"这一严重失效模式）
> ＋ **P1 = C-3**（驱动侧把可空性做实，支撑更精细的类型语义）
> ＋ **可选 = C-4**（给愿意显式处理者的出口）

---

## 8. 参考实现草案

> 以下为**示意**，供讨论；最终实现请以仓库既有风格（缩进 4 空格、`match` 表达式、错误信息用单引号字符串）为准。

```cangjie
// libs/fountain/f_orm/src/wrap/QueryResultWrap.cj

/**
 * 取值并对 NULL 做兜底：非 NULL 时返回裸值，NULL 时返回 None。
 *
 * 存在原因：真实数据库驱动上报的 typeName 是 JDBC 风格（如 'DateTime'），
 * 不携带可空信息，toMap() 无从区分"该列非空"与"该列恰好有值"，
 * 一旦某行该列为 NULL，get<T>() 抛异常会让 mapList() 整批作废。
 */
private func valueOrNone<T>(index: Int64): Any {
    match (getOrNull<T>(index)) {
        case Some(v) => v
        case None => None<T>
    }
}

public func toMap(): HashMap<String, Any> {
    let map = HashMap<String, Any>()
    for ((column, index) in columnInfoMap) {
        map[column] = match(columnInfos[index].typeName) {
            case 'SqlChar' | 'SqlVarchar' | 'String' | 'Rune' => valueOrNone<String>(index)
            case 'SqlNullableChar' | 'SqlNullableVarchar' | 'Option<String>' | '?String'
                 | 'Option<Rune>' | '?Rune' => getOrNull<String>(index)
            // …… 其余分支同理：非可空变体名 → valueOrNone<T>(index)
            case 'SqlDate' | 'SqlTime' | 'SqlTimeTz' | 'SqlTimestamp' | 'DateTime' =>
                valueOrNone<DateTime>(index)
            case 'SqlNullableDate' | 'SqlNullableTime' | 'SqlNullableTimeTz'
                 | 'SqlNullableTimestamp' | 'SqlNullableTimestampTz'
                 | '?DateTime' | 'Option<DateTime>' => getOrNull<DateTime>(index)
            case _ => throw SqlException("Unsupported typeName ${columnInfos[index].typeName}")
        }
    }
    map
}
```

```cangjie
// libs/fountain/f_orm/src/SqlExecutor.cj
// 逐行容错版（示意）：坏行不影响好行，异常信息带行号定位
public func mapListLenient(): (ArrayList<HashMap<String, Any>>, ArrayList<String>) {
    execute<(ArrayList<HashMap<String, Any>>, ArrayList<String>)> { result =>
        let list = ArrayList<HashMap<String, Any>>()
        let errors = ArrayList<String>()
        var rowNo = 0
        while (result.next()) {
            rowNo++
            try {
                list.add(result.toMap())
            } catch (e: Exception) {
                errors.add("row ${rowNo}: ${e.message}")
            }
        }
        (list, errors)
    }
}
```

**配套测试建议（可用 `f_mockdb`，无需真实数据库）**：

```cangjie
// 1) 值非 NULL → map 内容与改动前逐字节一致（回归保护）
// 2) 某行某列为 NULL → 不再抛异常；该列在 map 中为 None；同批次其它行完好
// 3) 未知 typeName → 仍抛 SqlException（保持既有契约）
```

---

## 9. 我们想请教作者的 8 个问题

这 8 个问题是我们最想得到的答复，**无论最终是否接受 C-1/C-2，理解设计意图本身对我们也很重要**。

1. **`toMap()` 按 `typeName` 选 `get` / `getOrNull`，是否有意要求驱动上报可空变体名**
   （`'SqlNullableXxx'` / `'Option<X>'` / `'?X'`）？
   如果是，**这份契约写在哪里**？（我们在 `f_orm/README.md`、`docs/` 与 `std.database.sql` 里都没找到；
   `README` 明确说 `ColumnInfo` / `typeName` **未提及**。）
   如果不是，那么当真实驱动报 `'DateTime'` 时，`toMap()` 的预期行为是"抛异常"还是"返回 NULL"？

2. **`ColumnInfo.nullable` 的定位是什么？**
   它是"协议层拿不到真值时的保守占位（恒 true）"，还是"应该被驱动尽量如实填充"？
   目前 f_orm **完全不读它**（唯一读 `.nullable` 的地方读的是 `DataType.nullable`，那是 PO 映射元数据）——
   这是有意区分，还是遗漏？

3. **列级可空性在 PostgreSQL 协议里不可得（§3.1）这件事，作者是否已知？**
   如果已知，是否接受"**可空性只能在行级判定**"这一前提，
   从而把 f_orm 的取值策略从"按列选访问器"调整为"按行取 Option"（C-1 的思路）？

4. **`toMap()` 的 map 值类型改成 `Option<T>`（C-5）是否在计划内？**
   如果"早晚要改"，我们愿意配合做一次生态普查 + 迁移指引；
   如果"永不改变"，那 C-1 的"裸值 + NULL 放 None"就是唯一能既保兼容又保安全的形态。

5. **`mapList()`「一行抛 ⇒ 整批抛」是有意的 fail-fast，还是仅仅因为 `toMap()` 会抛而顺带如此？**
   我们倾向于"**批量接口应当逐行容错**"（并给出坏行定位），但如果作者坚持 fail-fast，
   那 C-1 至少要把异常信息里的**行号/列名**补上——目前只有 `column type / column name`，
   排查时无法定位到是哪一行。

6. **`toMap()` 的兜底分支直接 `throw SqlException("Unsupported typeName …")`（`:999`）是否合适？**
   我们在 `src/plugin/cordis_host_services.cj` 里就留了注释「不使用 `mapList()`/`toMap()`，因为 `toMap()` 不支持 `uuid` 类型」。
   遇到驱动新增类型时，**整条原生 SQL 通道直接不可用**。
   是否可以改为"退化为 `String`"或"抛异常但不影响其它列"？

7. **是否已有相关 issue / PR / 讨论？**
   如果我们直接提 PR（§10），是否更希望走「先 issue 讨论方案、再提 PR」，
   还是可以直接给一个带测试的补丁？（我们注意到仓库有 `skills/fountain-developer` 技能包，
   其中「在框架仓库内开发框架自身」流程要求走 OpenSpec 规格驱动，
   若流程上需要先写 spec 提案，我们也可以按该格式准备。）

8. **`f_orm` 的 `mapList()` / `toMap()` 目前测试覆盖为 0（§4.3）——这是有意留白，还是待补？**
   如果上游愿意接收，我们愿意提供**基于 `f_mockdb` 的免数据库回归用例集**
   （含 NULL / 未知类型名 / 类型不匹配 / 大结果集四个维度）。

---

## 10. 我们可以承担的工作

| 项 | 我们能做的 |
|---|---|
| 复现用例 | 基于 `f_mockdb` 的免数据库用例（§2.3），可直接进 `f_orm` 的 `orm_test` 目录 |
| 补丁 | C-1 / C-2 的实现 + 回归测试（§8 草案可作起点） |
| 驱动侧配合 | `pgsql-driver` 侧实现 C-3（查 `pg_attribute.attnotnull` 填 `ColumnInfo.nullable`），并单独提 PR 到 `aibrary/pgsql-driver` |
| 文档 | 若采纳，在 `f_orm/README.md` 增补「原生 SQL / NULL 语义 / 驱动 typeName 契约」一节（当前**完全缺失**） |
| 生态普查 | 我们可以先在 `uctoo` 全仓统计 `mapList()` / `firstToMap()` 的调用点与写法分布，给出迁移影响面数据 |
| 上线验证 | 我们会在自己的项目上先落地并回归，把结果反馈给上游 |

---

## 11. 附录

### 11.1 环境、版本与上游核对

| 项 | 值 |
|---|---|
| 我们的工程 | `uctoo` / `agentskills-runtime`，仓颉 `cjc 1.1.3` |
| fountain vendored 快照 | `apps/agentskills-runtime/libs/fountain/`（f_orm 快照最新改动时间 **2026-08-21**，其中 `QueryResultWrap.cj` 为 2026-07-31；**无** `f_orm/README.md`，落后于上游 master） |
| 上游仓库 | `https://gitcode.com/Cangjie-SIG/fountain`（模块文档链接亦指向 `gitcode.com/Cangjie-TPC/fountain`），Apache-2.0，f_orm 作者署名 **WuJingrun（吴京润）** |
| 上游核对时间 | **2026-12-03**（在线读取 `master` 的 `f_orm/src/wrap/QueryResultWrap.cj`） |
| 上游核对结论 | `toMap()` 的 `DateTime` / `SqlNullableTimestamp` 两个分支**与我们的快照逐字一致** ⇒ 问题在上游当前状态同样成立 |
| 驱动 | `pgsql-driver` v1.0.0（`https://gitcode.com/aibrary/pgsql-driver.git`），PostgreSQL 16 实测 |
| 数据库 | PostgreSQL 16（`127.0.0.1:5432`） |

### 11.2 证据坐标索引

| 编号 | 位置 | 内容 |
|---|---|---|
| E1 | `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:41-43` | `get<T>(index)` = `getOrNull<T>(index).getOrThrow()` ⇒ NULL 即抛 |
| E2 | `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:44-72` | `getOrNull<T>(index)` 内部按 `column.typeName` 调 `result.getOrNull<T>(i)`，值以 `Option<T>` 缓存（NULL 安全） |
| E3 | `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:954-962` | 按列名取值的 `get<T>(columnName)` / `getOrNull<T>(columnName)` |
| E4 | `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:966-1000` | `toMap()`：按 `typeName` 选访问器；`:999` 未知类型名直接抛 |
| E5 | `libs/fountain/f_orm/src/SqlExecutor.cj:524-532` | `mapList()`：逐行 `toMap()`，一行抛整批抛 |
| E6 | `libs/fountain/f_orm/src/SqlExecutor.cj:499` | `firstToMap()`：同一条 `toMap()` 路径 |
| E7 | `libs/fountain/f_orm/src/QueryMapper.cj:66-99` | PO 映射路径：可空性来自 `DataType.nullable`（映射元数据），NULL 安全 ⇒ 与原生 SQL 路径语义不一致 |
| E8 | `libs/fountain/f_orm/src/*_test.cj`、`src/orm_test/*` | `mapList` / `toMap` 命中数 **0** ⇒ 无行为测试、无 NULL 回归保护 |
| E9 | `libs/pgsql-driver/src/resultset.cj:65-82` | 驱动取值层：`get` 遇 NULL 抛并提示改用 `getOrNull`；`getOrNull` 遇 NULL 返回 `None` ⇒ **符合标准契约，清白** |
| E10 | `libs/pgsql-driver/src/value.cj:107-113` | `ColumnInfo.nullable` 恒 `true`，注释明写「RowDescription 不携带非空约束信息」 |
| E11 | `libs/pgsql-driver/src/value.cj:117-147` | `cangjieTypeName(oid)`：只按 OID 映射，报 JDBC 风格非可空变体名 |
| E12 | `libs/fountain/f_mockdb/src/QueryResult.cj:37-46` | mockdb 的 `get/getOrNull` 语义与真实驱动一致 ⇒ §2.3 的免数据库复现成立 |
| E13 | `libs/fountain/f_mockdb/src/mockdb.cj:77-95` | `MOCKDB.addQueryResultRow` / `addQueryResultColumnInfo(name, nullable, typeName)` ⇒ 可精确构造 NULL 场景 |
| E14 | 上游 master `f_orm/src/wrap/QueryResultWrap.cj`（2026-12-03 在线核对） | `toMap()` 的 `DateTime` / `SqlNullableTimestamp` 分支逐字未变 |

### 11.3 我们侧的实测输出（修复前 / 修复后对照）

```jsonc
// 修复前（缺陷仍在）
GET /api/v1/uctoo/sync/summary
{"success": true, "data": {"agent": {"synced": 9, ...},
                           "config": {"synced": 0, "pending": 0, "failed": 0, "total": 0}}}   // ← 恒全 0

GET /api/v1/uctoo/sync/status/config?sourcePath=TOKLENS_API_KEY
HTTP 404  {"success": false, "reason": "Not found"}

// 修复后（调用侧 coalesce 兜底 + epoch 哨兵 + 单行聚合）
GET /api/v1/uctoo/sync/summary
{"success": true, "data": {"config": {"synced": 66, "pending": 0, "failed": 0, "total": 66}}}

GET /api/v1/uctoo/sync/status/config?sourcePath=TOKLENS_API_KEY
HTTP 200  {"entityType":"config","entityId":"TOKLENS_API_KEY","sourcePath":"TOKLENS_API_KEY",
           "syncStatus":"synced","declaredValue":"***","effectiveValue":"***",
           "pendingRestart":false,"sensitive":true}      // ← 无 lastSyncAt 字段（本来就没有）
```

服务端日志（修复前）：`getConfigSummary failed:` 反复出现，**异常消息为空**（因为异常在 f_orm 内部被包装/丢失），
这是本提案最直接的推动力——**可观测性太差**。

### 11.4 术语表

| 术语 | 含义 |
|---|---|
| `typeName` | `ColumnInfo` 的属性，f_orm 用它决定如何取值；真实驱动报 JDBC 风格名（`DateTime`/`Int32`/…） |
| 可空变体名 | f_orm `toMap()` 认识的 `SqlNullableXxx` / `Option<X>` / `?X` 一类字符串 |
| 行级 NULL 位图 | PostgreSQL `DataRow` 消息中的 bit mask，逐行标记哪些列为 NULL |
| `DataType.nullable` | f_orm **PO 映射元数据**里的可空标记（与 `ColumnInfo.nullable` 是两回事） |
| 行级 vs 列级可空 | 列级＝"这一列在表定义上允许 NULL"；行级＝"这一行的这一列的值是 NULL" |

---

## 12. 后续：上游已修复（2026-12-03 17:45 后的核对）

> 本章是**我们致谢并回报进展**用的续篇。核心结论：**上游已按我们提案的 C-1 方向修复，我们已在自己的项目里同步落地并完成适配**。

### 12.1 上游修复的事实

| 项 | 值 |
|---|---|
| 上游 commit | `9e3dc502f7058ec700e75ad40f11ea77fe009d07` |
| 提交标题 | `fix(orm): 修复 toMap 忽略列可空属性导致的异常` |
| 作者 / 时间 | runningW（吴京润） / 2026-12-03 17:45:49 +0800 |
| 改动范围 | **1 个文件、17 增 1 删** —— 仅 `f_orm/src/wrap/QueryResultWrap.cj` |
| 核对方式 | `git clone --depth 1 --filter=blob:none --sparse https://atomgit.com/Cangjie-TPC/fountain.git`，HEAD = `f026a0e`（`Merge branch 'sts/1.3.x'`） |

**修复内容**（`toMap()` 内）：

```diff
+            let columnInfo = columnInfos[index]
+            let nullable = columnInfo.nullable
             map[column] = match(columnInfo.typeName) {
-                case 'SqlChar' | 'SqlVarchar' | 'String' | 'Rune' => get<String>(index)
+                case 'SqlChar' | 'SqlVarchar' | 'String' | 'Rune' where nullable => getOrNull<String>(index)
+                case 'SqlChar' | 'SqlVarchar' | 'String' | 'Rune' => get<String>(index)
                 ...（其余 13 个类型分支同样成对拆开）
```

即**每个类型分支拆成「可空 ⇒ `getOrNull<T>()`」与「非可空 ⇒ `get<T>()`」两支**，
合计 **14 个 `where nullable => getOrNull<` 分支** —— 与我们提案的 **C-1** 方向一致。

**上游明确保留的**：`SqlNullable*` / `Option<T>` / `?T` 那批"可空变体名"分支**一个都没删**。
按我们的理解，这是历史原因（早期 `std.database.sql` 文档与 API 定义不明确），
作者不敢贸然删除 —— 这也正是 §4.1 里我们称之为"死分支"的那批。

### 12.2 我们侧的落地结论：可以**原样同步**（附契约同构证明）

我们最担心的是"上游 master 的 `QueryResultWrap` 已经大改过，我们 vendored 的是旧版 `1.0.45`，
补丁可能打不上"。实际逐字比对后，**这个担心不成立**：

| 维度 | 上游 master | 我们 vendored `1.0.45` | 是否同构 |
|---|---|---|---|
| 取值器组织方式 | `makeReader(result, typeName)(i + indexStartsWith)` 闭包 | 内联 `match(column.typeName)` 分发 | **结构不同，但语义等价** |
| `list` 缓存里存的内容 | 驱动返回的 `Option<T>` | 驱动返回的 `Option<T>` | ✅ 完全一致 |
| 匹配结构 | `case x: T => x` → `case x: ?T => x` | `case x: T => x` → `case x: ?T => x` | ✅ 完全一致 |
| `getOrNull<T>` 返回 | `Option<T>` | `Option<T>` | ✅ 完全一致 |
| `get<T>` 行为 | 裸值，NULL 时抛 | 裸值，NULL 时抛 | ✅ 完全一致 |
| 上游多出的能力 | `indexStartsWith` 偏移、`noteStreamCell`/`hadStream` 流标记、按列名取值 | 无 | 我们不需要 |

**⇒ 结论**：上游的"成对分支"修法**可以直接搬进我们旧版 `getOrNull`**，
`getOrNull` 本身**无需任何改动** —— 这正是我们担心的兼容性问题不存在的原因。

### 12.3 我们不能整体升级，只能最小侵入式同步（**给后来者的提醒**）

上游 master 的 `f_orm` 已整体重构，**与我们的 vendored `1.0.45` 不兼容**：

| 维度 | 上游 master | 我们 vendored `1.0.45` |
|---|---|---|
| `cjpm.toml` | `cjc-version = "1.2.0"`、`version = "1.3.2022"` | `cjc-version = "1.1.3"`、`version = "1.0.45"` |
| 测试依赖 | `[test-dependencies] "fountain::f_mockdb" = {path = "../f_mockdb"}` | `[dependencies] f_mockdb = {path = "../f_mockdb"}`（包名 `f_mockdb`，非 `fountain::f_mockdb`） |
| `QueryResultWrap` 能力 | 按列名取值、`makeReader` 抽取、`indexStartsWith`、`hadStream` | 无上述任一 |
| 其测试文件 | `QueryResultWrap_test.cj` / `SqlArgBinding_test.cj` / `InputStreamOwnership_test.cj` | 只有 `ORMConfig_test.cj` / `DatabasePool_test.cj` |

上游 master 的 `QueryResultWrap_test.cj`（10.3 KB，6 个 `@TestCase`）**不能直接搬运**，
它依赖 `MOCKDB.clearQueryResult()` / `MOCKDB.addQueryResultColumnInfo(...)` /
`ORMConfig.getIndexStartsWith` / `ORMConfig.genKey` / 按列名 `getOrNull<T>('id')` / `Config.set`
—— 这些 API 在 `1.0.45` 里**一个都没有**。

**⇒ 我们采取的策略**：**只同步 `toMap()` 这一个修复**（最小侵入、逐字对齐上游），
不整体升级 `f_orm`。回归测试则**自己写**（用自带 stub，见 §12.4）。

### 12.4 我们的落地清单（可作为其他使用者的参考）

| 项 | 位置 | 内容 |
|---|---|---|
| 同步修复 | `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj` | `toMap()` 加 `columnInfo`/`nullable` 局部变量 + 14 个类型分支成对拆分（**与上游逐字一致**；本地另保留 `'SqlTimestampTz'` / `'SqlNullableTimestampTz'` 两个驱动扩展） |
| 回归测试 | `libs/fountain/f_orm/src/wrap/QueryResultToMapNullable_test.cj` | 5 个 `@TestCase`：NULL 不抛 / Some 值 / 裸值兼容 / 混合行全返回 / 非空列仍抛。**用自带 stub 而非 `MockQueryResult`**（vendored `f_mockdb` 的 `getOrNull` 有索引错位缺陷，见下） |
| 调用点适配 | 5 个读值辅助函数 | `ConfigSyncStatus.asText/asBool/asInt32/asDateTime`、`PublicCompaniesController.anyToString`、`ConfigProjectionWriter.asText`、`ConfigWriteMetadata.readMetadataText/readMetadataBool`、`ConfigWriteValueGuard.readConfigValueText` —— 全部改为**裸值与 `Option<T>` 双形态兼容** |
| 调用点适配（补充） | `cordis_host_services.cj` 的 `anyToJsonValue` | 补 11 个 `Option<T>` 分支 —— 原实现会把 `Option<Int64>` 落到兜底分支被**静默降级为 `JsonValue.Null`**（数据无声丢失）。SQL NULL 显式落 `JsonValue.Null` |
| 验证工具 | `scripts/tc/verify_f_orm_nullable.py` | 5 条静态检查（S-1~S-5，读源码判定）+ 5 条黑盒回归（F-1~F-6） |

**为什么不用 `f_mockdb` 的 `MockQueryResult`**：vendored `1.0.45` 的
`MockQueryResult.getOrNull<T>(index)` 写的是 `match(rowData[index])`，
而 `rowData` 是"行数组的数组"(`ArrayList<Array<Any>>`) ⇒ **用列下标去索引行列表**，
取到的根本不是本行的单元格；`rowIndex` 从未参与取值。
上游 master 已修（改为 `[rowIndex][index]`）并加了越界抛 `SqlException` 与 `closed_` 语义，
但我们不能为了一个测试去动 vendored 库 ⇒ 改用自带 stub。

### 12.5 一个必须讲清楚的后果：**map 值一律变成 `Option<T>`**

上游修法按 `ColumnInfo.nullable` 分支，而 **PostgreSQL 协议不携带列级 NOT NULL 约束**
（`RowDescription` 没有这一项），所以驱动只能**对所有列一律上报 `nullable = true`**
（我们的驱动在 `libs/pgsql-driver/src/value.cj` 里就是这么做的，注释明写
"RowDescription 不携带非空约束信息，故统一返回 true"）。

**⇒ 修复后，`mapList()` / `firstToMap()` 返回的 map 里，值一律是 `Option<T>`，不再是裸 `Int32`。**

这对使用者是一个**破坏性变更**，上游公告里似乎没有强调，我们在 §12.6 单独列出。

### 12.6 我们想反馈给作者的三点（承 §9 的 8 个问题）

1. **建议在 `f_orm` 的 README / CHANGELOG 里明确标注这是一次 breaking change**，
   并给出一行迁移写法（`case o: Option<Int32> => ...`）。
   我们自己在适配时用了「双形态兼容」的保守写法（先匹配裸值、再匹配 `Option<T>`），
   它对**修复前**的旧数据与**修复后**的新数据都成立，是推荐的迁移姿势。
2. **C-2（`mapList()` 逐行容错 / 返回行号 / `mapListLenient`）在 master 上仍未实现**。
   我们核对了 master 的 `f_orm/src/SqlExecutor.cj`，未见相关新增。
   我们认为它比 C-1 更重要 —— **一行坏整批抛**是"静默查不到数据"的放大器，
   即便列可空性判断完全正确，任何一次类型不匹配仍会让整批数据消失。
3. **驱动侧的 `ColumnInfo.nullable` 仍然只能恒 `true`**（我们理解这是协议限制，非驱动缺陷）。
   如果 f_orm 能提供一种"按需探测列级 NOT NULL"的可选机制
   （例如查 `pg_attribute.attnotnull`），收益会很大：既能让 `nullable` 真正表达列级约束，
   也能让 `toMap()` 对 NOT NULL 列继续返回裸值，把 breaking change 收窄到真正可空的列。
   我们可以单独向 `pgsql-driver` 提 PR 实现这一探测。

### 12.7 我们这边的状态

- ✅ 上游修复已同步落盘（`toMap()` 与上游**逐字一致**，14 个分支）
- ✅ 调用点适配完成（5 个读值辅助函数 + `cordis_host_services.cj` 的 `anyToJsonValue`，共 6 处双形态兼容）
- ✅ 回归测试已写（5 个 `@TestCase`，基于自带 stub）
- ✅ 验证工具已交付（`scripts/tc/verify_f_orm_nullable.py`，静态检查 5/5 通过）
- ⏳ **待人工编译与实测**（`cjpm build` → `cjpm test` → 重启 runtime → 黑盒回归）

**给上游的一句话**：修复方向与我们的 C-1 提案一致，落地成本很低（对我们是"改一个文件 + 适配 5 个读值点"）。
唯一的成本是 **§12.5 的 breaking change**，建议在 CHANGELOG 里显式说明。
如果 C-2 能跟进，我们愿意再提一份 PR 附回归用例。

---

**再次感谢。** 无论结论是"驱动该改"还是"f_orm 该改"还是"用法该改"，
我们都非常希望得到一份明确的口径，以便在 `uctoo` 侧把这条铁律从"调用侧兜底"升级为"框架保证"。
如有需要，我们可以补充可运行的最小工程、SQL 与日志原始记录。
