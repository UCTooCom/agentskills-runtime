# 历史 `operate_log` 数据处置 —— 排查清单与决策选项

> **状态：【已拍板 —— 选 A「不动」】历史 `operate_log` 行全部保留，不删除、不掩码、不归档。**
> 本文件已完成决策闭环，后续不再作为阻塞项；§2 的排查清单转为**留档参考**（不再需要执行）。
>
> 关联任务：`tasks.md` T-011（B 块步骤 8）、T-021（出口闸口判据「历史 `operate_log` 数据处置为待人工决策项」→ 已在 2026-12-02 解除）。
>
> ⚠️ **选 A 的已知后果（随决策一并接受）**：历史 `operate_log.params` 中的明文敏感值**原样保留在库里**。本轮改造只堵住了「新增写入」，**不追溯历史**。若后续发生数据库泄露或备份外流，历史明文会随之暴露。缓解手段只能是"限制 `operate_log` 表访问权限 / 缩短备份保留期"，属运维侧动作，不在本次工程范围内。

---

## 1. 为什么要单独立这份清单

改造前，操作日志中间件（`src/app/core/middleware/OperateLogMiddleware.cj`）**无条件**把请求体原文以 `_body` 写进 `operate_log.params`：

```cj
if (req.body.size > 0) {
    params.add("_body", req.body)   // ← 原文，无任何脱敏
}
```

中间件是**全局挂载**的（`main.cj` 的 `setupMiddlewares`），覆盖全部 `/uctoo/config/*` 写接口。
于是「通过 `/config/key/:key` 写入一把密钥」这个动作，会把密钥明文**复制进审计表**。

本轮改造（T-011 B 块）已经把**新增**写入堵住：

- 配置写入路由 → `operate_log` 降级为无 body 的路由级记录（`_body` 记 `{}`）；
- 其余路由 → 按 `SensitiveKeyRule` 对 JSON / 表单里的敏感键名掩码；
- 权威审计改由 Gateway 写的 `sync_log` 承担（可按 `source_path = env_key` 检索到操作人与结果）。

但**历史数据仍在库里**。是否清理、怎么清理，牵涉「审计完整性 vs 密钥泄漏」的权衡，需要人来拍板。

---

## 2. 排查清单（只读 SQL，执行前请先备份）

> ⚠️ 以下语句**只读**，不改数据。执行前请先按既有流程做一次 `operate_log` 备份
> （`pg_dump --data-only --column-inserts`），把备份文件路径记入验收报告。

### 2.1 配置写入路由的历史行总量

```sql
SELECT count(*) AS config_route_rows
FROM operate_log
WHERE route LIKE '%/uctoo/config/%'
  AND deleted_at IS NULL;
```

### 2.2 其中 params 含疑似敏感键名的行（**优先排查**）

```sql
SELECT id, created_at, route, method, creator,
       left(params, 800) AS params_head
FROM operate_log
WHERE route LIKE '%/uctoo/config/%'
  AND deleted_at IS NULL
  AND params ~* '(api_key|secret|password|passwd|token|private_key|access_key|auth_core|encryption_key|enc_key|database_url|connection_url)'
ORDER BY created_at DESC;
```

> 关键词清单与 `SensitiveKeyRule` 的 12 个关键词**逐字一致**（大小写不敏感）。
> 注意 `params` 是扁平串，`_body` 里的 JSON 字段名会被拼进同一个串，所以正则能命中。

### 2.3 其它路由中命中敏感键名的行（**不限于配置路由**）

登录、令牌签发、第三方凭据类接口的 body 里同样可能带 `password` / `token` / `api_key`，
它们不在配置路由清单里，但同样是历史泄漏面：

```sql
SELECT route, count(*) AS rows, min(created_at) AS first_at, max(created_at) AS last_at
FROM operate_log
WHERE deleted_at IS NULL
  AND params ~* '(api_key|secret|password|passwd|token|private_key|access_key|auth_core|encryption_key|enc_key|database_url|connection_url)'
GROUP BY route
ORDER BY rows DESC;
```

### 2.4 `_body` 非空且未命中任何敏感键名的行（**低风险，可不动**）

```sql
SELECT count(*) AS body_rows_without_sensitive_keyword
FROM operate_log
WHERE deleted_at IS NULL
  AND params LIKE '%_body%'
  AND params !~* '(api_key|secret|password|passwd|token|private_key|access_key|auth_core|encryption_key|enc_key|database_url|connection_url)';
```

### 2.5 值形态判定（区分"键名命中"与"值真命中"）

正则命中**键名**不等于命中**真值**。要判断是否真的泄漏了密钥原文，
需要拿 `.env` 现存真值去比对（**该比对只在本机执行，不要把真值写进任何脚本或日志**）：

```sql
-- 取配置表里所有敏感键（只取键名与掩码，不取真值）
SELECT env_key, is_sensitive, value
FROM config
WHERE env_key IS NOT NULL
  AND deleted_at IS NULL
  AND is_sensitive IS TRUE
ORDER BY env_key;
```

拿到键名清单后，在本机用 `.env` 的真值对 `operate_log.params` 做逐条比对，
**只输出"命中/未命中"的布尔结论，不输出真值本身**。

---

## 3. 决策选项（供拍板）

> **本节为历史留档**：已于 2026-12-02 拍板选 **A**，见 §3.2。

| 选项 | 动作 | 审计完整性 | 密钥泄漏面 | 代价 | 适用判断 |
|---|---|---|---|---|---|
| **A. 不动** | 保留全部历史行 | ✅ 完整 | ❌ 泄漏面原样保留 | 零 | 只想要"新增不再漏"，且能接受历史日志已被外部获取的风险 |
| **B. 定向掩码** | 只对 2.2/2.3 命中的行，把敏感键的值替换为 `***`（SQL `regexp_replace`） | ⚠️ 保留行数与时间线，值被改写 | ✅ 消除明文 | 一次 UPDATE，需先备份 | 推荐：**保留"谁在何时动了哪个键"的审计能力，同时消除明文** |
| **C. 删除命中行** | 删除 2.2/2.3 命中的行 | ❌ 审计断档 | ✅ 消除明文 | 行消失，不可恢复 | 只在"审计完整性可让位于密钥泄漏"时被拍板 |

### 3.1 选项 B 的参考写法（**待拍板后再执行，不要现在跑**）

```sql
-- ① 先备份（必做）
-- pg_dump --data-only --column-inserts -t public.operate_log -f operate_log_backup.sql

-- ② 把 params 里形如 "key":"value" 的敏感键值替换为 ***
UPDATE operate_log
SET params = regexp_replace(
        params,
        '("?(api_key|secret|password|passwd|token|private_key|access_key|auth_core|encryption_key|enc_key|database_url|connection_url)"?\s*[:=]\s*"?)[^",}\s&]+',
        '\1***',
        'gi'
    ),
    updated_at = now()
WHERE deleted_at IS NULL
  AND params ~* '(api_key|secret|password|passwd|token|private_key|access_key|auth_core|encryption_key|enc_key|database_url|connection_url)';
```

> ⚠️ 这条正则**不保证 100% 覆盖**所有形态（嵌套 JSON、数组、URL 编码等）。
> 掩码后必须用 §2.5 的真值比对**复验**：真值命中数必须为 0。
> 复验不通过时**不要**继续扩大 UPDATE 范围，改为人工逐行确认。

### 3.2 决策记录

| 项 | 内容 |
|---|---|
| 拍板人 | 用户（项目负责人） |
| 拍板时间 | 2026-12-02 |
| 选定选项 | **A —— 不动**（保留全部历史行，不删除、不掩码、不归档） |
| 备份文件路径 | 不适用（A 不产生任何写操作，无需备份） |
| 复验结论（真值命中数） | 不适用（A 不修改数据，无需真值比对复验；§2.5 比对法作为留档参考保留） |
| 执行人与时间 | 不适用（无执行动作） |
| 决策依据 | 本轮 P0 改造已堵住**新增**写入的明文泄漏（`operate_log` 降级 + `SensitiveKeyRule` 掩码 + `sync_log` 权威审计）；历史数据保留审计完整性优先于消除明文 |
| 遗留风险 | 历史 `operate_log.params` 明文敏感值原样保留（见文首⚠️） |

> **本决策的边界**：仅针对**历史存量**数据。T-011 B 块的验收口径（新增写入 `operate_log.params` 真值出现次数=0）**不因选 A 而放宽**，仍为强制项。

---

## 4. 与出口闸口的关系

`tasks.md` T-021 的验收项原文：

> 历史 `operate_log` 数据处置保留"待人工决策"标注，**无擅自删除/归档方案**。

该判据的含义是"AI 不得擅自删历史数据"，而非"永远不得有人拍板"。2026-12-02 用户拍板选 A 后：

- **本轮 P0 代码改造不依赖本文件的执行** —— 新增写入早已堵住；
- T-021 的验收项**已闭环**：判据为"**不得擅自删除/归档**"，选 A 完全满足（零删改）；
- §3.2 决策记录已回填，§2 排查清单转为留档参考；
- `tasks.md` T-021 与 T-038 的"待人工决策"标注已同步解除（见 `tasks.md` 修订记录 2026-12-02）。

---

## 5. 参考位置

| 位置 | 说明 |
|---|---|
| `src/app/core/middleware/OperateLogMiddleware.cj` | 脱敏改造后的中间件（新增写入的堵漏点） |
| `src/app/services/uctoo/SensitiveKeyRule.cj` | 12 关键词判定单点（本清单的正则清单必须与之逐字一致） |
| `src/app/services/uctoo/ConfigWriteGateway.cj` | 写 `sync_log` 审计（配置写入的权威审计载体） |
| `src/app/services/sync/SyncLogService.cj` | `sync_log` 写入，`creator` 只接受 UUID |
| `sql/uctooDB.sql:6169` | `operate_log` 建表语句（`params text NOT NULL`，无长度限制、无脱敏） |
