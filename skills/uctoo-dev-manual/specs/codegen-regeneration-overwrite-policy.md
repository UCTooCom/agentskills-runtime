# 代码生成器重生成覆盖策略（crudgen / crudweb）

> 结论先行：**crudgen 是增量覆盖（安全），crudweb 是整文件覆盖（危险）**。二者的「保护区」语义完全不同，名字却相似，极易误判。
>
> 本文结论基于源码实测 + 产物结构比对（2026-11-30 复核），对应工具版本：
> `src/app/tools/crudgen/`（`TemplateEngine.cj` / `CrudGenerator.cj`）、`src/app/tools/crudweb/`（`WebCrudGenerator.cj`）。

---

## 1. 覆盖行为对照表

| 生成器 | 产物 | 写入方式 | 有保护区标记时 | 无保护区标记时 |
|--------|------|----------|----------------|----------------|
| **crudgen** | 五层 PO/DAO/Service/Controller/Route | `TemplateEngine.updateFile()` | **增量**：头部 + `//#region AutoCreateCode`…`//#endregion AutoCreateCode` 重生成 + 标记之后全部保留 | **整文件覆盖**（静默，且打印「已创建新文件」误导） |
| **crudgen** | `registry/AutoRouteConfig.cj` | 纯插入 | 按 `"<table>"` 幂等去重，import 插到 services 块前、路由插到 `// ==================== CRUD 路由配置 ====================` 之后 | 只插入，不覆盖手写内容 |
| **crudgen** | `.env`（行级权限开关） | 纯插入 | `ROW_LEVEL_PERMISSION_<table>=true`，`contains` 幂等 | 插到 `# ========== End Row Level Permission Config ==========` 之前 |
| **crudweb** | `src/views/database/<db>/<table>/index.vue` | `writeFile()` | **无差别整文件覆盖** | 同左 |
| **crudweb** | `.../components/add-<table>.vue` | `writeFile()` | **无差别整文件覆盖** | 同左 |
| **crudweb** | `.../components/<table>-table.vue` | `writeFile()` | **无差别整文件覆盖** | 同左 |
| **crudweb** | `.../components/edit-form.vue` | `writeFile()` | **无差别整文件覆盖** | 同左 |
| **crudweb** | `src/store/models/<db>/<table>.ts` | `writeFile()` | **无差别整文件覆盖**（模板里的 `//#region Human-Code Preservation` **只是注释，生成器不做区域合并**） | 同左 |
| **crudweb** | `src/store/models/<db>/index.ts` | 追加 | 导出行存在则跳过（幂等） | 同左 |

### 1.1 关键源码依据

**crudgen 增量逻辑**（`crudgen/TemplateEngine.cj:50-130`）：

```
if (文件存在 && 有 start 标记 && 有 end 标记 && end > start) {
    header  = existing[0..startIdx]          // 头部（package/import）保留
    footer  = existing[endIdx+len..size]     // 标记之后的自定义区保留
    newMiddle = 新生成的 region 对
    writeFile(header + newMiddle + footer)   // 增量
} else {
    writeFile(newContent)                    // ★ 整文件覆盖，且打印「已创建新文件」
}
```

**crudweb 全覆盖逻辑**（`crudweb/WebCrudGenerator.cj:1175-1190`）：自带的 `writeFile()` 直接 `File.writeTo(path, ...)`，
**与 `TemplateEngine` 无关**，不存在任何区域合并分支。生成器的 5 处写文件调用
（`:273` index.vue、`:286/:433` add-*.vue、`:446/:582` *-table.vue、`:594/:753` edit-form.vue、`:765/:786` model.ts）
全部走这条路径。

### 1.2 两个必须记住的陷阱

1. **crudgen 目标文件缺标记 ⇒ 静默全覆盖。** 手滑删掉 `//#endregion AutoCreateCode`、或手工新建同名文件，
   下次重生成就整文件冲掉，且输出日志写的是「已创建新文件: …」，**看不出来是覆盖**。
2. **crudweb 的 `Human-Code Preservation` 区域名相似但语义为空。** 模板里有这个标记，人会自然以为「写进去就受保护」，
   实际生成器只把整段内容覆盖重写，标记连注释都不算。

---

## 2. 本仓库实测：哪些产物处于风险中

### 2.1 宿主侧（crudgen）—— 全部安全

`config` 表五层实测（`//#endregion` 之后的自定义代码行数）：

| 层 | 文件 | 总行 | 保护区标记 | 标记后自定义行 | 重生成后果 |
|----|------|------|-----------|--------------|-----------|
| PO | `models/uctoo/ConfigPO.cj` | 179 | ✓ | 1 | 安全 |
| DAO | `dao/uctoo/ConfigDAO.cj` | 415 | ✓ | 27 | 安全 |
| Service | `services/uctoo/ConfigService.cj` | 1415 | ✓ | **459** | 安全 |
| Controller | `controllers/uctoo/config/ConfigController.cj` | 1330 | ✓ | **537** | 安全 |
| Route | `routes/uctoo/config/ConfigRoute.cj` | 78 | ✓ | 29 | 安全 |

⇒ **只要自定义代码写在 `//#endregion AutoCreateCode` 之后，crudgen 重生成不会丢。**
本轮 `system-config-sync-v1` 的 T-014「管理页写入入口收敛」等逻辑全部在标记之后，符合该约束。

### 2.2 前端侧（crudweb）—— 存在真实丢失风险

**(a) 13 个 store model 含手写代码，共 931 行，处于无保护状态：**

| 文件 | 手写行数 |
|------|---------|
| `store/models/uctoo/company.ts` | 157 |
| `store/models/uctoo/tasks.ts` | 155 |
| `store/models/uctoo/permissions.ts` | 146 |
| `store/models/uctoo/uctoo_user.ts` | 133 |
| `store/models/uctoo/db_info.ts` | 88 |
| `store/models/uctoo/config.ts` | 66 |
| `store/models/uctoo/messages.ts` | 58 |
| `store/models/uctoo/i18.ts` | 31 |
| `store/models/uctoo/point_transactions.ts` | 31 |
| `store/models/uctoo/task_settlements.ts` | 29 |
| `store/models/uctoo/user_score.ts` | 15 |
| `store/models/uctoo/user_has_tasks.ts` | 14 |
| `store/models/uctoo/sms_log.ts` | 8 |

这些代码写在 `//#region Human-Code Preservation` 内（例如 `config.ts` 的 `getAllConfigs()` / `importConfig()`），
**但 crudweb 不认这个区**，重生成时 931 行会全部消失。

**(b) 3 个 vue 产物有功能性手改，重生成会回退成模板标准行为：**

| 文件 | 手改内容 | 重生成后果 |
|------|---------|-----------|
| `views/database/uctoo/db_info/components/db-info-table.vue` | `emptyRecycleBin()` 里加了「db_info 暂无 emptyRecycleBin API，使用批量硬删除替代」兜底 | 退化为调用不存在的 API |
| `views/database/uctoo/entity/components/entity-table.vue` | 硬删除分支加了行内注释与写法调整 | 手改消失 |
| `views/database/uctoo/config/components/add-config.vue` | 缺 `menu.recyclingBin` 开关两行（版本漂移） | 会**多出**这两行（属模板新增） |

**(c) 45 个 `add-*.vue` 缺 `menu.recyclingBin` 开关两行** ⇒ 模板后来新增了「回收站」开关，这些产物尚未重新生成，
重生成后会**自动多出**这两行（属好事，但 diff 会很大，需人工确认没有别的模板变更）。

---

## 3. 操作红线

### 3.1 重生成前（必做）

1. **先备份**：`git status` 确认工作区干净；不干净就先 `git stash` 或提交，避免把二开和生成产物混在一个 diff 里。
2. **只重生成本次要改的表**：`--table <表名>`，**不要用 `--all`**（`--all` 会把 100+ 张表全部重刷，931 行手写 model 一次性被冲掉）。
3. **前端先 dry-run 到临时目录**（`--output` 优先于 `WEB_CRUD_OUTPUT_DIR`，可安全隔离）：
   ```bash
   cd apps/agentskills-runtime
   cjpm run --skip-build --name magic.app.tools.crudweb \
     --run-args "--db uctoo --table config --output D:/tmp/crudweb-dry"
   ```
   然后 `diff -r D:/tmp/crudweb-dry/src apps/web-admin/src`，先看清要覆盖什么，再决定是否落盘。
4. **宿主侧确认标记存在**：重生成前先 `grep -c "//#endregion AutoCreateCode"` 检查目标文件五层是否都有标记，
   为 0 就要先补标记，否则会被静默整文件覆盖。

### 3.2 重生成后（必做）

5. **看 git diff，只看「保护区之外」的变化**：`git diff --stat` 后逐个确认自定义区未动。
6. **重点复核 `store/models/<db>/<table>.ts`**：这是前端唯一有手写代码且无保护的文件类型。
7. **核对 `AutoRouteConfig.cj`**：确认没有重复注册（生成器按 `"<table>"` 字符串去重，
   如果表名是别的字符串的子串，可能误判「已存在」而跳过注册）。
8. **核对 `.env`**：crudgen 会往 `.env` 追加 `ROW_LEVEL_PERMISSION_<table>=true`，注意它读的是**进程工作目录下的 `./.env`**，
   cwd 不在 `apps/agentskills-runtime` 就会写到别处。

### 3.3 定制代码放置约定

| 位置 | 规则 |
|------|------|
| 宿主 `.cj` | **必须**写在 `//#endregion AutoCreateCode` 之后（`//#endregion` 之前 = 保护区 = 会被覆盖）。生成器模板已在该位置预留「定制开发方法」注释块。 |
| 前端 `store/models/*.ts` | ⚠️ **写在哪里都会丢**（除非不做 crudweb 重生成）。二开应放在**独立文件**里（如 `src/store/models/uctoo/<table>-custom.ts`），由 model 文件 import；或直接手写一个不参与 crudweb 的模块。 |
| 前端 `views/**/*.vue` | ⚠️ 同上会被覆盖。定制逻辑放独立组件，生成文件只做引用。 |

---

## 4. 与 plugingen 的对比（plugingen 已做对）

`skills/uctoo-dev-manual/SKILL.md:160` 明确写：plugingen「同名同表只覆盖 AutoCreateCode 保护区（保留二次开发）」，
并要求「行为特性与 crudgen 的『保护区 / 多表 / 幂等追加』保持一致」。

⇒ **plugingen 的保护语义 = crudgen 的保护语义**，且 crudweb 尚未对齐。
若要统一，建议给 `WebCrudGenerator` 补一套区域合并（复用 `TemplateEngine.updateFile` 的思路，
但标记名不同：crudweb 用 `Human-Code Preservation`，且模型文件有**两处**该标记，需要支持多段分别合并）。

---

## 5. 复核方法（可复现）

```bash
# 1) 宿主侧：看五层保护区后的自定义体量
cd apps/agentskills-runtime/src/app
for f in models/uctoo/ConfigPO.cj dao/uctoo/ConfigDAO.cj \
         services/uctoo/ConfigService.cj \
         controllers/uctoo/config/ConfigController.cj \
         routes/uctoo/config/ConfigRoute.cj; do
  echo "$f -> $(awk '/^\/\/#endregion AutoCreateCode/{flag=1;next}flag' "$f" | grep -c .)"
done

# 2) 前端侧：找保护区内有手写内容的 model
cd apps/web-admin/src/store/models
grep -l -A200 "Human-Code Preservation" -r . | while read f; do
  n=$(sed -n '/#region Human-Code Preservation/,/#endregion Human-Code Preservation/p' "$f" \
      | grep -vc '^\s*$')
  [ "$n" -gt 2 ] && echo "$f -> $n 行"
done
```

> 注意：上面第 2 段用 `sed` 取的是**第一段**保护区。模型文件实际有**两段**该标记
> （`config.ts` 在第 5 行与第 124 行），第 2 段才是放业务方法的地方，统计时两段都要算。

---

## 6. 重生成后必做的两项手工修补（2026-12-01 实测）

即便 crudgen 保护区工作正常、自定义代码一行没丢，**新增列重生成后仍有两处生成器不会替你做的事**，不做就是编译失败或运行时数据缺失。

> **先分清「生成区」与「自定义区」（2026-12-01 补充，源于一次误判）**
>
> 重生成后 `git diff` 里会冒出大量「新增」——那是**生成器刚写进去的内容**，不是需要手工维护的代码。
> 判断归属只看一件事：**该 hunk 的旧行号是否落在 `//#region AutoCreateCode` ~ `//#endregion AutoCreateCode` 之间**。
>
> - **落在区内** ⇒ crudgen 产物（`PO` 字段声明 / 构造函数 / `toJsonValue` / 生成区 SQL 列清单 /
>   `map`→PO 反序列化 / CSV 导出列），**不要手工改**——重生成会覆盖；
> - **落在区后** ⇒ 手写代码，生成器完全不管，**DDL 每次加列都要自己同步**（本节 6.2 就是这类）。
>
> ⚠️ 典型误判：把「相对 git HEAD 的新增」当成「相对生成器的新增」。
> 若 HEAD 提交早于最近一次重生成，`git diff` 显示的「新增」全是生成器产物 —— **不需要回灌**。
> 本工程的逐 hunk 落地清单见 `specs/system-config-sync-v1/test-report.md` §11。

### 6.1 生成器会把单行 SQL 字符串的转义吃掉（必修，否则编译失败）

**症状**：crudgen 重生成 `DAO` 后，形如 `sql.append("select ... coalesce(\"key\", '') as \"key\" ...")` 的单行字符串，
被重写成 `sql.append("select ... coalesce("key", '') as "key" ...")` —— `\"` 退化成 `"`，
在仓颉单行字符串里构成未闭合字面量，编译必报词法错误。

**判据（重生成后必跑）**：

```bash
# 扫描生成区单行字符串里的未转义双引号
grep -rn 'sql.append("[^"]*coalesce("' apps/agentskills-runtime/src/app/dao/uctoo/*.cj
# 有输出即中招；注意已转义的合法行含 \"coalesce(\"key\"... 不会被这条匹配到
```

**修法**：把 `coalesce("key", '') as "key"` 改回 `coalesce(\"key\", '') as \"key\"`。
⚠️ **只在双引号单行字符串里改**；三引号 `'''...'''` 里的 `coalesce("key", '')` 是合法的，不要动。
⚠️ 该行若有 `${}` 插值，别用增加转义层数的办法，抽变量（见 cangjie-coder SKILL「单行字符串禁止反斜杠」）。

### 6.2 自定义区的 SELECT 列清单不会跟着新列更新（必修，否则新字段读出 None）

**症状**：新列生成进了 `PO` 字段声明与生成区 SQL，但 `//#endregion AutoCreateCode` **之后**的自定义 DAO 方法
（如 `findConfigByEnvKey`/`findConfigsByGroup`/`findAllEnvConfigs`）里的 `select ... from <table>` 仍是旧列清单。
生成器不碰这些 SQL ⇒ 经这些方法读取的 `PO` 新字段全是 `None`，前端/Service 拿不到三态数据。

**判据**：比对生成区与自定义区的列清单是否一致：

```bash
grep -n 'last_synced_at from config' <DAO文件>        # 自定义区旧清单
grep -n 'write_source from config' <DAO文件>          # 新列清单
# 若自定义区 SQL 仍止于旧末列，而 PO 已声明新字段 ⇒ 必须手工补列
```

**修法**：在自定义区每个 `select` 的列清单末尾补上新列（与生成区保持一致）。
这些 SQL 在三引号里，补列不需要转义。**每次加列都要做这一步**，因为保护区不会自动同步。

### 6.3 前端 dry-run 产物的合并口径（按需）

crudweb `--output` dry-run 的产物**不要整文件覆盖**——它同时夹带模板版本漂移（label 国际化、
`filterConditions` 重写、回收站开关的 i18n 化），动辄 200+ 行无关变更，还会覆盖手写业务方法。

正确口径：**只合并本轮确实需要的字段声明**（如新列的 `@Str/@Bool/@Attr declare`），
且合并后与 dry-run 的字段声明 `diff` 应为零；手写区（如 `config.ts` 的 7 个业务方法）必须保留。
功能性前端改造（如三态渲染）应作为独立任务排期，不要搭便车混进 crudweb 重生成。
