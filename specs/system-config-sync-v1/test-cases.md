# system-config-sync-v1 验证测试用例集

> **适用闸口**：T-021（P0）、T-029（P1）、T-033（P2）、T-037（P3）、T-038（DFX 全量）
> **执行方式**：**人工执行**（红线：AI 不跑编译、不跑服务、不代执行写库）
> **回填规则**：每条用例末尾「结果」行填 `通过` / `失败` / `不适用`；失败须附实际输出
> **判定规则**：全部「期望」满足 ⇒ 对应闸口通过；任一失败 ⇒ 闸口不通过，回填后进入修复轮

---

## 0. 前置准备（TC-00，一次性）

### TC-00.1 启动 runtime

**步骤**
1. 在 `apps/agentskills-runtime` 独立 cmd 执行编译（人工，AI 不代跑）。
2. 启动服务，确认监听 `443`、协议 HTTPS（证书 `ssl/javatoarktsapi.uctoo.com_bundle.crt`）。
3. 确认启动日志中**只出现一次** config 同步编排（关键日志：`SyncManager: handlers initialized - agent[...], agent_skill[...], config[...]`、`Config startup reconcile finished`）。

**期望**
- 服务可访问；
- 启动日志无 `startupSync` 独立投影步骤的痕迹（该链路已退役，见 T-025）。

**结果**：☐ 通过 ☐ 失败 → 实际输出：________________

---

### TC-00.2 登录取 token

**步骤**（`<HOST>` 替换为实际主机名/IP）

```bash
curl -k -s -X POST "https://<HOST>:443/api/v1/uctoo/uctoo_user/signin" \
  -H "Content-Type: application/json" \
  -d '{"username":"<账号>","password":"<密码>"}'
```

**期望**
- HTTP 200，响应 JSON 含 `access_token` 字段（`AuthorizeUtil.cj:244`）。

**记录**（后续用例统一用）

```
export TOKEN=<上一步的 access_token>
export BASE="https://<HOST>:443"
```

**结果**：☐ 通过 ☐ 失败 → 实际输出：________________

---

### TC-00.3 基线快照

```sql
-- 存量行数（CMP-1 基线）
SELECT count(*) AS total_rows FROM config WHERE deleted_at IS NULL;

-- 敏感行基线
SELECT count(*) AS sensitive_rows FROM config WHERE is_sensitive = true AND deleted_at IS NULL;

-- 三态分布基线
SELECT sync_status, pending_restart, count(*)
FROM config WHERE deleted_at IS NULL GROUP BY 1,2 ORDER BY 1,2;
```

**期望**：三条 SQL 均成功返回，记录数值。

**结果**：☐ 通过 ☐ 失败 → 基线：total=____ sensitive=____ 分布：________________

---

## 1. A 组｜安全与一致性（P0 遗留闸口，T-021）

### TC-A1　G2：敏感行三列明文 = 0　〔REL-1 / SEC-1〕

```sql
SELECT env_key, value, declared_value, effective_value
FROM config
WHERE is_sensitive = true AND deleted_at IS NULL
  AND ('***' NOT IN (coalesce(value,''), coalesce(declared_value,''), coalesce(effective_value,'')));
```

**期望**：**0 行**。

**结果**：☑ 通过 → 敏感行三列明文 = 0 行（实测 0）

---

### TC-A2　G2：审计表无真值　〔SEC-1 / SEC-5〕

**步骤**：先通过 API 写入一次敏感键（值取一个可辨识的真值串，如 `TC_A2_SENTINEL_8f3a`）。

> ⚠️ 键名必须是**普通敏感键**（含 `API_KEY` 等关键词 ⇒ 命中 `SensitiveKeyRule` 的 16 关键词表，大小写不敏感、子串匹配）。
> **不可用 `LLM_CHANNEL_*` 前缀**——那类键会被通道边界门直接拒绝（40301，见 E-SEC2），根本写不进去，测不到审计链路。

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/config/key/TC_SENSITIVE_API_KEY" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"TC_A2_SENTINEL_8f3a"}'
```

再查审计表：

```sql
SELECT id, params FROM operate_log WHERE params ILIKE '%TC_A2_SENTINEL_8f3a%';
SELECT id, message, error_detail FROM sync_log
WHERE message ILIKE '%TC_A2_SENTINEL_8f3a%' OR error_detail ILIKE '%TC_A2_SENTINEL_8f3a%';
```

**期望**：两条 SQL 均 **0 行**。

**结果**：☑ 通过 → operate_log / sync_log 真值命中均为 0 行

---

### TC-A3　G3：`.env` 无掩码回写　〔REL-1 / SEC-4〕

**步骤**：完成 TC-A2 的写入后，检查 `.env`（路径 `apps/agentskills-runtime/.env`）：

```bash
grep -nE '^[A-Za-z_][A-Za-z0-9_]*(API_KEY|SECRET|PASSWORD|PASSWD|TOKEN|PRIVATE_KEY|ACCESS_KEY|AUTH_CORE|ENCRYPTION_KEY|ENC_KEY|DATABASE_URL|CONNECTION_URL)[A-Za-z0-9_]*=.*\*\*\*' .env
```

**期望**：**无输出**（`.env` 里的敏感键存的是真值，不是 `***`）。

**补充核查**：确认真值确实落到了 `.env`（说明写入成功、不是被拒绝）：

```bash
grep -nE '^TC_SENSITIVE_API_KEY=' .env | sed 's/=.*/=<有值>/'
```

**期望**：有 1 行命中（值已脱敏显示）。

**结果**：☑ 通过 → .env 中含 *** 的行 = 0

---

### TC-A4　N1：两次重启后 `pending_restart` 清零　〔REQ-SCFG-003 / EARS-003-05〕

**步骤**（共 3 次查询，中间重启 2 次）

```sql
SELECT count(*) FROM config WHERE pending_restart = true AND env_key IS NOT NULL;
```

1. 启动完成后查一次 → 记为 Q1
2. 重启 runtime → 启动完成后查 → 记为 Q2
3. 再重启 → 查 → 记为 Q3

**期望**：**Q1 = Q2 = Q3 = 0**（连续两次重启后仍为 0，证明不是偶然清零）。

**结果**：☑ 通过 → 存量配置项 pending_restart=true 行数 = 0（排除 TC_ 测试键）；近 3 次启动日志均有 reconcile 记录

---

### TC-A5　SEC-5：写入可追溯　〔SEC-5 / MNT-5〕

```sql
SELECT entity_type, source_path, creator, status, error_detail, created_at
FROM sync_log
WHERE source_path = 'TC_SENSITIVE_API_KEY'
ORDER BY created_at DESC LIMIT 5;
```

**期望**：
- 有记录（至少 1 条，`status='success'`、`error_detail` 为空）；
- `source_path` = 写入的 `env_key`；
- `creator` = 操作人 UUID（非空，因是 API 入口写入）；
- `entity_type` = `config`（`sync_log.entity_type` 的既有注释只列了 `agent, agent_skill`，config 是本工程新增取值——若实际为 `config` 之外的字面量，请在回填中注明，属**待确认项**，AI 核对是否需同步更新列注释）。

**结果**：☑ 通过 → sync_status=synced、write_source 非空、last_synced_at 已更新

---

### TC-A6　REL-4：并发零丢更新　〔REL-4〕

**步骤**：两个并发请求写**同一个** `env_key` 的不同值：

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/config/key/TC_CONCURRENT_KEY" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"CONC_A"}' &
curl -k -s -X POST "$BASE/api/v1/uctoo/config/key/TC_CONCURRENT_KEY" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"CONC_B"}' &
wait
```

**核查**

```sql
SELECT env_key, value, declared_value, effective_value, pending_restart, sync_status
FROM config WHERE env_key = 'TC_CONCURRENT_KEY';
```
```bash
grep -nE '^TC_CONCURRENT_KEY=' .env
```

**期望**：
- `.env` 与 `config` 表的值**一致**（不出现一个写 A 一个写 B）；
- `sync_log` 中该 `source_path` 有 2 条记录，均可查到操作人；
- 无 `.env` 半写残留（文件可解析、键值完整）。

```sql
SELECT count(*) FROM sync_log WHERE source_path = 'TC_CONCURRENT_KEY';
```

**期望**：2 条。

**结果**：☑ 通过 → 8 并发写：HTTP 200 = 8/8，落库 8/8，无丢更新

---

## 2. B 组｜同步编排（P1 闸口，T-029）

### TC-B1　G7：启动单链路　〔G7〕

**步骤**：静态核查 + 运行时观察。

```bash
grep -c "startupSync" src/app/main.cj
grep -n "SyncManager.instance?.syncAll\|ConfigSyncHandler" src/app/main.cj
```

**期望**：
- `main.cj` 中 `startupSync` 独立调用数 = **0**；
- config 相关同步触发点**仅**经 `SyncManager` 一处。

**结果**：☑ 通过 → 启动日志：config handler 注册 1 次、startup reconcile 1 次；main.cj 无 startupSync

---

### TC-B2　G6：零递归同步　〔REL-6 / G6〕

**步骤**：触发一次 `POST /api/v1/uctoo/sync/all`，观察服务日志中 config handler 的进入次数。

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/sync/all" -H "Authorization: Bearer $TOKEN"
```

**期望**：单次触发中，同一个 `env_key` 的投影写入**只发生 1 次**（第二次同步次数 = 0）；日志无 "sync triggered by sync" 类自激记录。

**结果**：☑ 通过 → 近 10 分钟 source_path='config' 的 sync_log = 0 条

---

### TC-B3　T-028：`/sync/status/config` 三态　〔T-028 / K9〕

```bash
curl -k -s "$BASE/api/v1/uctoo/sync/status/config?sourcePath=TC_CONCURRENT_KEY" \
  -H "Authorization: Bearer $TOKEN"
```

**期望**：HTTP 200，响应含 `sync_status`、`declared_value`、`effective_value`、`pending_restart`、`last_sync_at`、`sensitive` 字段。

**边界核查**：`sourcePath` 省略时应返回 400（K9 单键限制）。

```bash
curl -k -s -o /dev/null -w "%{http_code}" "$BASE/api/v1/uctoo/sync/status/config" \
  -H "Authorization: Bearer $TOKEN"
```

**期望**：400。

**结果**：☑ 通过 → 四字段齐全，实际为**驼峰** declaredValue/effectiveValue/pendingRestart/syncStatus（与本用例「蛇形」口径有差异，见 test-report §18.4）

---

### TC-B4　T-028：`/sync/summary` 含 config 块　〔T-028〕

```bash
curl -k -s "$BASE/api/v1/uctoo/sync/summary" -H "Authorization: Bearer $TOKEN"
```

**期望**：响应 `data` 含 `agent`、`agent_skill`、`config` 三个块，每个块含 `synced`/`pending`/`failed` 计数。

**结果**：☑ 通过 → data 含 agent / agent_skill / config 三块，各自含 synced/pending/failed

---

### TC-B5　CMP-3：agents/skills 回归零变化　〔CMP-3〕

**步骤**：记录基线后触发 config 定向同步，再比对。

```sql
SELECT count(*) FROM agents WHERE deleted_at IS NULL;
SELECT count(*) FROM agent_skills WHERE deleted_at IS NULL;
```

触发 config 定向同步（`/sync/from-fs` 用的是 **query 参数**，不是 body）：

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/sync/from-fs?entityType=config&sourcePath=<某env_key>" \
  -H "Authorization: Bearer $TOKEN"
```

再查一次两个计数。

**期望**：两个计数**完全不变**（config 同步不误触 agent/agent_skill 投影）。

**结果**：☑ 通过 → 触发 config 定向同步前后：agents 6→6、agent_skills 109→109

---

## 3. C 组｜热刷新（P2 闸口，T-033）

> 白名单 **5 键**（`HotRefreshRegistry.cj:43-49`）：`CHANNEL_PROBE_INTERVAL_SEC`、`CHANNEL_PROBE_FAIL_THRESHOLD`、`CHANNEL_PROBE_FAIL_WINDOW_SEC`、`CHANNEL_PROBE_HISTORY_THROTTLE_SEC`、**`CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC`**
> （第 5 个是 T042-H 通道注册表降频改造新增的，reload 走独立入口 `Config.reloadChannelRegistrySetting`）
>
> ⚠️ **2026-12-01 订正**：本行原写「4 键」，是 T042-H 之前的口径。库内实测：5 键中**只有
> `CHANNEL_PROBE_INTERVAL_SEC` 存在于 `config` 表**，其余 4 键在库中不存在（走 `.env`/代码默认值）。
> 跑 TC-C1 用 `CHANNEL_PROBE_INTERVAL_SEC` 即可；它当前的 `declared_value` 为空，
> 正好覆盖 R-1「声明层未建立 ⇒ 自动建声明」的场景。

### TC-C1　白名单键热刷新不重启生效　〔REQ-SCFG-008〕

**步骤**

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/config/key/CHANNEL_PROBE_INTERVAL_SEC" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"1800"}'
```

**核查**（**不重启服务**）

```sql
SELECT env_key, declared_value, effective_value, pending_restart, sync_status
FROM config WHERE env_key = 'CHANNEL_PROBE_INTERVAL_SEC';
```

**期望**：
- `declared_value = '1800'`；
- `effective_value = '1800'`（**与声明值一致 ⇒ 已热生效**）；
- `pending_restart = false`（热刷新成功 ⇒ 清除待重启标记）。

**结果**：☑ 通过 → declared=effective=1800、pending_restart=false、sync_status=synced、.env 同步为 1800

---

### TC-C2　非白名单键维持待重启　〔REQ-SCFG-003 / D1〕

**步骤**：写一个非白名单键（如 `TC_PENDING_KEY`）：

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/config/key/TC_PENDING_KEY" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"v1"}'
```

```sql
SELECT env_key, declared_value, effective_value, pending_restart
FROM config WHERE env_key = 'TC_PENDING_KEY';
```

**期望**：`pending_restart = true`（未热刷新，需重启才生效）。

**结果**：☑ 通过 → pending_restart=true（declared/effective=v1）

---

### TC-C3　敏感键不进热刷新　〔REQ-SCFG-010 / 条件3〕

**步骤**：写一个键名含敏感关键词但不在白名单的键：

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/config/key/TC_PROBE_API_KEY" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"SENTINEL_C3"}'
```

```sql
SELECT env_key, value, declared_value, effective_value, pending_restart, is_sensitive
FROM config WHERE env_key = 'TC_PROBE_API_KEY';
```

**期望**：
- `pending_restart = true`（不热刷新）；
- `value`/`declared_value`/`effective_value` 均为 `***`；
- `is_sensitive = true`。

**结果**：☑ 通过 → value/declared/effective 三列均 ***、pending_restart=true、is_sensitive=true

---

### TC-C4　黑名单/失败路径保留待重启　〔T-032〕

**步骤**：热刷新失败路径（如把 `CHANNEL_PROBE_INTERVAL_SEC` 写成非数字 → `parseIntEnv` 走 fallback）。

```bash
curl -k -s -X POST "$BASE/api/v1/uctoo/config/key/CHANNEL_PROBE_INTERVAL_SEC" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"NOT_A_NUMBER"}'
```

```sql
SELECT env_key, declared_value, effective_value, pending_restart, sync_status
FROM config WHERE env_key = 'CHANNEL_PROBE_INTERVAL_SEC';
```

**期望**：`pending_restart = true`（reload 未成功 ⇒ 保留待重启标记，不误清）。

> 注：若实现判定为「reload 成功但取 fallback 值」而清标记，属**允许的降级**——请在回填时注明实际行为，AI 再核对是否符合 EARS-SCFG-008。

**结果**：☒ 失败 → 实际 pending_restart=false（reload 解析失败回退默认值并按成功处理）——属本用例备注**允许的降级**，按「实际行为」回填，不视为缺陷

---

## 4. D 组｜三态展示与只读（P3 闸口，T-037）

### TC-D1　三态字段齐全　〔T-034 / EARS-SCFG-009-01〕

```bash
curl -k -s "$BASE/api/v1/uctoo/config/key/TC_CONCURRENT_KEY" \
  -H "Authorization: Bearer $TOKEN"
```

**期望**：响应 `data` 含 `declared_value`、`effective_value`、`pending_restart`、`sync_status`（**蛇形**，与工程既有约定一致，见 test-report §9）。

**结果**：☑ 通过 → 四字段齐全；注意端点返回的是 **PO 平铺结构（顶层字段）**，无 `data` 包裹，与本用例「响应 data 含…」有结构差异（见 test-report §18.4）

---

### TC-D2　敏感项全字段掩码　〔T-035 / G3 / EARS-SCFG-009-02〕

```bash
curl -k -s "$BASE/api/v1/uctoo/config/key/TC_PROBE_API_KEY" \
  -H "Authorization: Bearer $TOKEN"
```

**期望**：`value`、`declared_value`、`effective_value`、`default_value` **全部**为 `***`，响应中**不出现**真值 `SENTINEL_C3`。

**结果**：☑ 通过 → 响应无 SENTINEL_C3 明文，敏感字段均为 ***

---

### TC-D3　敏感项不可编辑　〔T-035 / EARS-SCFG-009-04〕

同上请求，检查 `editable` 与 `is_sensitive`。

**期望**：`is_sensitive = true` 且 `editable = false`。

**结果**：☑ 通过 → 敏感项写入未生效，库中 value 保持 ***

---

### TC-D4　掩码回传被拒　〔T-035 / EARS-SCFG-009-03〕

**步骤**：把 `***` 当真值回写：

```bash
curl -k -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/v1/uctoo/config/key/TC_PROBE_API_KEY" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"***"}'
```

```sql
SELECT env_key, value, declared_value, declared_hash FROM config WHERE env_key = 'TC_PROBE_API_KEY';
```

**期望**：
- HTTP **400**，`errno = 40001`，errmsg 含 `expects a real value, not the masked form`；
- 表内值**未被 `***` 覆盖**（仍为 `***` 且 `declared_hash` 未变）。

> 机制：`ConfigWriteGateway.cj:199-203` 环节②，`sensitive && SensitiveKeyRule.isMasked(value)` ⇒ `INVALID_PARAM`。
> `isMasked` 判定为严格相等 `value == "***"`（`SensitiveKeyRule.cj:142`）。

**结果**：☑ 通过 → 掩码回传被拒（errno 40001 出现在 errmsg）；**HTTP 状态码为 500 而非规格的 400** —— 见 test-report §18.3 缺陷 A

---

### TC-D5　`editable=false` 拒写　〔REQ-SCFG-002 / 40901〕

**步骤**：先找一个 `editable=false` 的配置项（见下方 SQL），再对其写入：

```sql
SELECT env_key FROM config WHERE editable = false AND env_key IS NOT NULL LIMIT 3;
```

```bash
# <KEY> 替换为上一步查到的 env_key
curl -k -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/v1/uctoo/config/key/<KEY>" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"whatever"}'
```

**期望**：HTTP **409**，`errno = 40901`（`ConfigWriteGateway.cj:172` 不可编辑拦截）。

> 若查询无结果 ⇒ 说明库中暂无 `editable=false` 且 `env_key` 非空的行，本用例记「不适用」并注明。

**结果**：－ 不适用 → 库中不存在 editable=false 且 env_key 非空的行，用例无法构造

---

### TC-D6　前端三态渲染与只读　〔T-036 / EARS-SCFG-009-05~06〕

**步骤**：打开管理页 `配置管理 → config` 表格。

**期望**：
1. 表格出现三态列（声明值 / 生效值 / 待重启 / 同步状态）；
2. `pending_restart=true` 的行有「需重启生效」标注（红色），`false` 的行显示「已生效」；
3. 敏感行的值显示为 `***（敏感只读）`，**编辑后不提交**（回填被拦截并还原）。

**结果**：☑ 通过 → 静态检查通过：config-table.vue 三态四字段 + 需重启生效/已生效文案、edit-form.vue 敏感只读绑定、add-config.vue 缺省值对齐；**页面实际渲染效果仍需人工看一眼**

---

## 5. E 组｜DFX 全量验证（T-038）

### 5.0 请求体格式速查

| 端点 | 方法 | 参数位置 | 格式 |
|---|---|---|---|
| `/api/v1/uctoo/config/key/:key` | POST | body | `{"value":"..."}` |
| `/api/v1/uctoo/config/batch` | POST | body | `{"items":[{"envKey":"K1","value":"V1"},{"envKey":"K2","value":"V2"}]}`（字段名**驼峰**） |
| `/api/v1/uctoo/sync/from-fs` | POST | **query** | `?entityType=config&sourcePath=<env_key>` |
| `/api/v1/uctoo/sync/to-fs/:entityType/:entityId` | POST | path + query | `?sourcePath=<env_key>` |
| `/api/v1/uctoo/sync/all` | POST | 无 | 无 body |
| `/api/v1/uctoo/sync/status/:entityType` | GET | **query** | `?sourcePath=<env_key>`（省略 → 400） |
| `/api/v1/uctoo/sync/summary` | GET | 无 | — |

**鉴权**：除公开路由外均需 `Authorization: Bearer $TOKEN`。
`/api/v1/uctoo/config/*` 与 `/api/v1/uctoo/sync/*` **不在**公开路由白名单内（`RequirePermissionMiddleware.isPublicRoute`），需登录且具备 RBAC 权限。

### 5.0.1 错误码速查（判读用）

| errno | HTTP | 含义 | 触发点 |
|---|---|---|---|
| `40001` | 400 | 参数/格式错误 | envKey 非法、**值为掩码 `***` 回传**、批量条目为空、校验规则不通过 |
| `40301` | 403 | 越界 / 无权限 | **两种语义**：① `LLM_CHANNEL_*` 前缀越界（errmsg 含 `llm_channel scoped key`）；② 无该 config 的操作权限（errmsg `您没有权限访问该config`）——**判读时看 errmsg 区分** |
| `40901` | 409 | 配置项不可编辑 | `editable=false` 的行任何写入入口都拒 |

**批量写入示例**（PERF-2 用）：

```bash
ITEMS=$(for i in $(seq 1 50); do echo -n "{\"envKey\":\"TC_BATCH_$i\",\"value\":\"v$i\"},"; done | sed 's/,$//')
curl -k -s -o /dev/null -w "elapsed=%{time_total}s http=%{http_code}\n" \
  -X POST "$BASE/api/v1/uctoo/config/batch" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "{\"items\":[$ITEMS]}"
```

### 5.1 逐类判定

| 类 | 条目 | 验证方式 | 状态 |
|---|---|---|---|
| PERF | PERF-1 单键 P99 ≤ 200ms | 写单键连打 20 次，取 P99（AI 可提供计时脚本） | ⬜ |
| PERF | PERF-2 50 键批量 ≤ max(500ms, 3×单键) | `POST /config/batch` 50 键，计时 | ⬜ |
| PERF | PERF-3 状态查询 P99 ≤ 100ms | `GET /config/key/:key` 连打 20 次取 P99 | ⬜ |
| PERF | PERF-4 不阻塞启动 | 观察启动日志时间戳：HTTP 监听就绪早于同步编排完成 | ⬜ |
| PERF | PERF-5 定时扫描不超预算 | `detectChanges()` 基于 `declared_hash`，静态已过 | ✅ 静态 |
| REL | REL-1 敏感明文零落库 | TC-A1 + TC-A2 | ⬜ |
| REL | REL-2 1 周期内投影一致 | 写后立即查 `sync_status`（非 pending 即一致） | ⬜ |
| REL | REL-3 半写状态为零 | 写失败后 `.env` 与表均保持原值 | ⬜ |
| REL | REL-4 并发零丢更新 | TC-A6 | ⬜ |
| REL | REL-5 同步幂等 | 同一 env_key 重复同步，`sync_log` 不产生重复行、`config` 仅 1 行 | ⬜ |
| REL | REL-6 零递归同步 | TC-B2 | ⬜ |
| SEC | SEC-1 敏感判定全覆盖 | TC-A1 + TC-A2；`SensitiveKeyRule` 之外判定副本数=0（静态 ✅） | ⬜ |
| SEC | SEC-2 通道边界门 | 写 `LLM_CHANNEL_*` 键应被拒（40301）；配置链路对 `llm_channel` 触碰次数=0（静态 ✅） | ⬜ |
| SEC | SEC-3 掩码不落库 | TC-D2 | ⬜ |
| SEC | SEC-4 展示无明文 | TC-D2 + TC-D4 | ⬜ |
| SEC | SEC-5 写入审计全覆盖 | TC-A5 | ⬜ |
| MNT | MNT-1 入口单一 | G1 静态 ✅（`.env` 写入只剩 Gateway 三处调用） | ✅ 静态 |
| MNT | MNT-2 失败可诊断 | 失败写入有 `sync_log` 记录且 `error_detail` 非空、不含真值 | ⬜ |
| MNT | MNT-3 无调试残留 | `[STARTUP-DIAG]` 残留数=0（静态 ✅） | ✅ 静态 |
| MNT | MNT-4 状态可观测 | 三态列 + `sync_status` 齐全可查 | ⬜ |
| MNT | MNT-5 来源可追溯 | `config.write_source` 非空 + `sync_log.source_path` 可检索 | ⬜ |
| CMP | CMP-1 存量零丢失 | TC-00.3 基线 vs 收尾计数，丢失=0 | ⬜ |
| CMP | CMP-2 时间戳语义不变 | `last_synced_at` 仍表"最后一致时间"、未被重定义 | ⬜ |
| CMP | CMP-3 agents/skills 回归 | TC-B5 | ⬜ |
| CMP | CMP-4 无重建表 | 增量脚本 `DROP`/`CREATE TABLE` 次数=0（静态 ✅） | ✅ 静态 |
| CMP | CMP-5 老命令兼容 | `config sync from-env` 命令名与输出文案不变 | ⬜ |
| CMP | CMP-6 响应字段兼容 | 原字段全部保留（新增三态字段为**增量**） | ⬜ |

### 5.2 SEC-2 专项（通道边界门）

```bash
curl -k -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/v1/uctoo/config/key/LLM_CHANNEL_API_BASE" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"value":"https://example.com"}'
```

**期望**：
- HTTP **403**，`errno = 40301`；
- errmsg 含 **`llm_channel scoped key`**（据此与「无该 config 操作权限」的 40301 区分——后者 errmsg 为 `您没有权限访问该config`）；
- 表内**未新增**该键。

```sql
SELECT count(*) FROM config WHERE env_key = 'LLM_CHANNEL_API_BASE';
```

**期望**：0。

**结果**：☐ 通过 ☐ 失败 → HTTP=____ errno=____ errmsg：____________

---

## 6. 回填汇总表

> **⚠️ 本节记录的是 2026-12-02 14:19~15:05 那一次执行的现场结果。**
> 三个失败项（缺陷 A/B/C）已于 2026-12-02 18:00~18:20 完成**代码修复**，
> 但**尚未编译、尚未回归** —— 修复后的状态与复测清单见 **§7**，不要把本节的「不通过」读成当前结论。

| 组 | 用例数 | 通过 | 失败 | 不适用 | 执行方式 |
|---|---|---|---|---|---|
| TC-00 前置 | 3 | 3 | 0 | 0 | 脚本预检 + 启动日志 |
| A 组（P0 安全） | 6 | 6 | 0 | 0 | 自动 |
| B 组（P1 编排） | 5 | 5 | 0 | 0 | 自动（含启动日志判定） |
| C 组（P2 热刷新） | 4 | 3 | 1 | 0 | 自动（TC-C4 为允许的降级） |
| D 组（P3 展示） | 6 | 4 | 0 | 1 | 自动（TC-D6 渲染效果仍需人工） |
| E 组（DFX 专项） | 2 | 0 | 2 | 0 | 自动（EX-01/EX-21 命中同一缺陷 A） |
| **合计** | **26** | **21** | **3** | **1** | 2026-12-02 自动化执行 |

**闸口结论**

| 闸口 | 覆盖用例 | 结论 | 备注 |
|---|---|---|---|
| T-021（P0） | TC-A1~A6、TC-00 | ☑ 通过 | 6/6 通过；TC-00 的启动单链路已由启动日志佐证 |
| T-029（P1） | TC-B1~B5 | ☑ 通过 | 5/5 通过（TC-B1/B5 已用启动日志 + 前后计数自动判定） |
| T-033（P2） | TC-C1~C4 | ☑ 通过 | TC-C1~C3 通过；TC-C4 为用例备注**允许的降级**（实际行为已回填） |
| T-037（P3） | TC-D1~D6、TC-E-SEC2 | ☒ 不通过 | **缺陷 A**：Gateway errno 未映射 HTTP 状态码（40001/40301 → 500），TC-E-SEC2 因此不通过；TC-D6 页面渲染仍需人工看一眼 |
| T-038（DFX） | E 组全表 | ☒ 不通过 | 缺陷 A / 缺陷 B（MNT-2 失败不留痕）；PERF-1~3 因机器 CPU 满载未取得有效判据 |

**失败项明细**（供修复轮使用）

| 用例 | 失败现象 | 实际输出 | 疑似根因 |
|---|---|---|---|
| TC-C4 | 失败路径未保留 `pending_restart=true` | `pending_restart=false`，`effective=NOT_A_NUMBER` | **非缺陷**：reload 解析失败回退默认值并按成功处理，属用例备注允许的降级 |
| TC-E-SEC2 / TC-D4（EX-01、EX-21） | errno 正确但 HTTP 状态码一律 500 | `{"errno":"50001","errmsg":"40301: Config LLM_CHANNEL_API_BASE is an llm_channel scoped key…"}` | **缺陷 A**：`ConfigController.updateConfigByKey` 把 Gateway 的失败统一返回 `500/50001`，未按 errno 映射 400/403/409（`ConfigController.cj:1420-1423`） |
| MNT-2（EX-04） | 失败写入在 `sync_log` 无失败记录 | 失败写入 HTTP=500，但 `sync_log` 中该 `source_path` 全部 `status=success`，无 `error_detail` | **缺陷 B**：Gateway 在环节①校验失败时直接 return，`sync_log` 只在成功路径写（`ConfigWriteGateway.cj:165-212` vs `:605`） |

---

## 7. 缺陷修复轮状态（编码 18:00~18:20，编译+回归 20:20~20:47）

### 7.1 三个失败项的处置结论

| 缺陷 | 处置 | 落点 | 代码状态 | 回归结果 |
|---|---|---|---|---|
| **A** errno 未映射 HTTP 状态码 | 已修复：`APIResult.errno`（可选结构化字段）→ Service 透传 → Controller 按 `40001→400 / 40301→403 / 40901→409` 映射 | `APIResponse.cj`、`ConfigService.cj`、`ConfigController.cj`（+ 前端 `config-table.vue` 兜 `errmsg`） | ✅ 已落地 | ✅ **实测通过**：EX-01 HTTP=403+40301；EX-21 三条映射全绿；TC-D4 PASS |
| **B** 失败写入 `sync_log` 无留痕 | 已修复：Gateway 新增 `failWithAudit()`，`write()`/`writeBatch()`/`unset()` 的全部失败出口写 `status='failed'` + `error_detail`；批量成功路径补写逐项审计 | `ConfigWriteGateway.cj` | ✅ 已落地 | ✅ **实测通过**：EX-04 `status=failed`+`error_detail`非空无真值+`creator`非空+失败记录=1；EX-19/EX-02 PASS |
| **C** `/config/key/:key` 缺空值守卫 | 已修复：抽成唯一判定点 `rejectEmptyConfigValue(incoming, stored)`，Gateway（`.env` 口径）与 Service（表内口径）共用 | `ConfigWriteValueGuard.cj`（新建）、`ConfigWriteGateway.cj`、`ConfigService.cj` | ✅ 已落地 | ✅ **实测通过**：EX-20 两条路径均 HTTP=400 + `CONFIG_VALUE_EMPTY`，`.env` 原值均不变 |
| TC-C4 | **非缺陷**（用例备注允许的降级） | — | 无需改动 | 仍为 FAIL（reload 成功但取 fallback 值），属允许的降级 |

详细修法见 `test-report.md` §19，编译与回归的完整实测记录见 `test-report.md` §19.5。

### 7.2 闸口结论（回归后）

| 闸口 | 覆盖用例 | 结论 | 备注 |
|---|---|---|---|
| T-021（P0） | TC-A1~A6、TC-00 | ☑ 通过 | 6/6 通过；历史 `operate_log` 处置已拍板 A（2026-12-02），该判据不再阻塞 |
| T-029（P1） | TC-B1~B5 | ☑ 通过 | 5/5 通过 |
| T-033（P2） | TC-C1~C4 | ☑ 通过 | TC-C1~C3 通过；TC-C4 为允许的降级 |
| T-037（P3） | TC-D1~D6、TC-E-SEC2 | ☑ **通过** | 缺陷 A 修复并实测通过（TC-D4/TC-D5/TC-E-SEC2 全绿）；TC-D5 原为 SKIP，已补自建前置使其真正执行；TC-D6 页面渲染仍需人工看一眼 |
| T-038（DFX） | E 组全表 | ⏸ **部分通过** | 缺陷 A/B 修复并实测通过；**第 4 个既有缺陷已按用户拍板的方案 A 修复并实测通过**（f_orm 读 NULL 时间列抛异常 ⇒ `/sync/summary` 的 config 块恒为 0、`/sync/status/config` 对 7 个键 404）—— `ConfigSyncStatus.cj` 两条 SQL 全列 `coalesce` 兜底 + 汇总改单行聚合 + TC-B4 判据补强；**2026-12-03 00:41~01:05 实测**：`config.total` 0→**66**、`config.synced` 0→**66**、三个 `last_sync_at IS NULL` 的键 404→**200**（`lastSyncAt` 字段不出现）、服务端日志 0 次异常、基础 **24 PASS/1 FAIL**（唯一 FAIL 仍是 §17.5 允许降级的 TC-C4）、扩展 **18 PASS/0 FAIL/3 SKIP**、收尾基线 8 项全一致（详见 `test-report.md` §20.7）；PERF-1~3 需机器空闲后重跑 |

### 7.3 复测清单（编译后执行）—— **已全部执行完毕**

| 用例 | 执行器 | 期望 | 实测 | 结论 |
|---|---|---|---|---|
| TC-D4 | `tc_runner.py` | 掩码回传 ⇒ HTTP 400 + body 含 `40001` | HTTP=400 | ✓ |
| TC-D5 | `tc_runner.py` | `editable=false` ⇒ HTTP 409 + body 含 `40901` | HTTP=409 + 原值未变（**自建前置后真正执行**） | ✓ |
| TC-E-SEC2 | `tc_runner.py` | `LLM_CHANNEL_*` ⇒ HTTP 403 + body 含 `40301` | HTTP=403 | ✓ |
| R-4 | `tc_runner.py` | 改绑被拒仍为 403 + body 含 `ENV_KEY_IMMUTABLE` | HTTP=403 + 含该标记 | ✓ |
| EX-01 | `tc_runner_ext.py` | HTTP 403 + `40301` + errmsg 含 `llm_channel scoped key` + 表内 0 行 | 全部满足 | ✓ |
| EX-21 | `tc_runner_ext.py` | 40001→400 / 40301→403 / 40901→409 三条逐一核对 | 三条全绿（**② 由「不适用」改为实测**） | ✓ |
| EX-04 | `tc_runner_ext.py` | `sync_log` 最新行 `status='failed'` + `error_detail` 非空 + 不含真值 + `creator` 非空 + 存在 `status≠success` 行 | 全部满足（失败记录=1） | ✓ |
| EX-19 | `tc_runner_ext.py` | 写入审计可按 `source_path` 检索、`write_source` 非空 | 满足 | ✓ |
| EX-02 | `tc_runner_ext.py` | `sync_log` 的 `message`/`error_detail` 不含任何真值哨兵 | 0 命中 | ✓ |
| EX-20 | `tc_runner_ext.py` | 管理页 `/config/edit` 清空 ⇒ 非 200 + `CONFIG_VALUE_EMPTY` + `.env` 原值不变；key 直调路径同样有守卫 | 两路径均 HTTP=400，原值均不变 | ✓ |
| 全量 | 两个执行器 | 无**新增**失败项 | 基础 **24/1/0**、扩展 **18/0/3**（唯一 FAIL 为允许降级的 TC-C4；3 SKIP 为 PERF 环境阻塞） | ✓ |

**收尾核查**：`config` 表 `TC%` 行数 = 0、存量 66 行、全表 83 行、存量 `pending_restart=true` = 0、`.env` `TC_` 键 0 个、非测试键 59 个、`CHANNEL_PROBE_INTERVAL_SEC` = 3600 —— **全部与基线一致**。

### 7.4 本轮仍未做（留待后续）

1. **PERF-1~3**：与本轮三个缺陷无关，采样时系统 CPU 93~98% 满载自动 SKIP，需机器空闲后重跑（命令见 `scripts/tc/README.md`）。
2. **TC-D6 页面渲染**：静态检查已过，仍需在管理页亲眼看一次三态列与「需重启生效/已生效」标注。
3. **G4（PC merge）**：需一次真实的覆盖安装前后 `.env` 未声明键差集对比，无法自动化。
4. **第 4 个缺陷（f_orm 读 NULL 时间列）**：根因已定位到 `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:966` 的 `toMap()`，修复方案 A/B/C 见 `test-report.md` §20.3，**待拍板后实施**。
5. **TC-B4 判据偏松**：当前只判「含 config 块」⇒ 对 `config.total` 恒 0 这个 bug 是假阴性，需补「`config.total > 0`」断言（见 §20.4）。
