# 二次开发前置准备 SOP：源码定位与 `.env` 路径校准

> **适用**：任何会调用 `loaddbinfo` / `crudgen` / `crudweb` / `plugingen` / `pluginuninstall`，或会在管理后台点「生成 API / 生成 Web / 生成插件」的二次开发任务。
> **门禁**：**未完成本 SOP，不得执行任何代码生成命令。** 生成工具会把文件写到特定目录，路径错了，命令照样打印「生成成功」，但产物落在旧仓库、仓库根或临时目录里，编译不到、菜单看不到，排查成本远高于先花两分钟核对路径。
> **参考工程文档**：[UctooMonorepoWorkspace 需求规格](../../../specs/UctooMonorepoWorkspace/spec.md) ｜ [设计文档](../../../specs/UctooMonorepoWorkspace/design.md) ｜ [任务清单](../../../specs/UctooMonorepoWorkspace/tasks.md)

---

## 0. 为什么必须先做这一步

代码生成工具**不接收"项目根目录"参数**，它们各自按「进程工作目录 + `.env` 变量」自己拼绝对路径：

| 工具 | 产物落点 | 路径由谁决定 |
|---|---|---|
| `crudgen` | `${cwd}/src/app/{models,dao,services,controllers,routes,registry}` | 默认 `./src/app`，可用 `--output` 覆盖（**无 `.env` 键**） |
| `crudweb` | `${WEB_CRUD_OUTPUT_DIR}/src/views/database/{库}/{表}/`、`${WEB_CRUD_OUTPUT_DIR}/src/store/models/{库}/` | `.env` 的 `WEB_CRUD_OUTPUT_DIR`，缺省 `./web-admin` |
| `plugingen` | `${cwd}/skills/{插件名}/` | 源码里写死 `./skills`（**无 `.env` 键**），须与 `SKILL_INSTALL_PATH` 对齐 |
| `pluginuninstall` | 同上（删 `skills/{插件名}/`） | 同上 |
| 管理后台「生成 API / 生成插件」 | `${CODE_GEN_BASE_PATH}/src/app/...`、`${CODE_GEN_BASE_PATH}/skills/...` | `.env` 的 `CODE_GEN_BASE_PATH`，缺省回退 `cwd` |

两条硬约束（都有源码依据）：

1. **`.env` 是按工作目录找的**：`src/app/main.cj:1117` 是 `let envPaths = [Path("./.env"), Path("../.env")]`。所以在别的目录启动，读到的根本不是这份 `.env`。
2. **`.env` 是最终权威**：`src/config/config.cj:33` 的 `EnvWrapper.load()` 会把 `.env` 的值 `setEnv()`，且注释明确「.env 文件值始终覆盖系统环境变量」。想把路径临时改到别处，改 OS 环境变量没用，必须改 `.env`。

历史上真正踩过的坑：`crudweb` 手册曾长期留着旧 v3 实测值 `…\uctoo-admin\apps\web-admin\web\src\views\...`（现已按 `apps/web-admin/src/...` 修正）。monorepo 完成 web 提层后，路径以 `.env` 的 `WEB_CRUD_OUTPUT_DIR` 为准。**拿旧路径去找产物会扑空。**

---

## 1. 五步流程

```
Step 1  定位 monorepo 源码根 WORKSPACE_ROOT
        ├─ 结构完整 → 记下绝对路径，进 Step 2
        └─ 找不到 / 有多个候选 / 结构不全 → 停下，询问客户源码位置（禁止猜）
                ↓
Step 2  校验目录结构，推导三个根路径
                ↓
Step 3  校准 <WORKSPACE_ROOT>/apps/agentskills-runtime/.env 的 4 个路径项
                ↓
Step 4  把工作目录切到 RUNTIME_HOME（否则 .env 与相对路径全部失效）
                ↓
Step 5  单表试跑 + 核对产物落点 → 通过后才批量生成
```

> 本 SOP 的所有检查命令都是**只读**的（`ls` / `git remote -v` / 读文件），不涉及编译。仓颉本体的 `cjpm build` 仍由人工在独立 cmd 执行，AI 不参与。

---

## 2. Step 1 — 定位 monorepo 源码根

### 2.1 标准来源

对外给二次开发者的集成 monorepo 是：

```bash
git clone https://atomgit.com/UCToo/UCToo.git
```

clone 出来的**仓库根目录**（含 `pnpm-workspace.yaml` 的那一层）就是 `WORKSPACE_ROOT`。

### 2.2 以「结构」为主判据，remote 只做辅助

不要只凭 `git remote -v` 判定。仓库存在几种合法变体，结构完全一致：

| 变体 | remote | 是否可作为开发根 |
|---|---|---|
| 对外集成 monorepo | `https://atomgit.com/UCToo/UCToo` | 可用（标准） |
| 内部私有开发仓（本机现状） | `https://atomgit.com/opencangjie/uctoo-nightly.git` | 可用（结构同构） |
| 个人 fork / 离线拷贝 / 解压的开发包 | 任意或无 remote | 可用（结构一致即可） |
| 开源快照仓 `products\uctoo` | gitee | 不作日常开发根（人工合并的发行快照） |
| 旧 v3 环境 `…\Delivery\uctoo-admin` | — | 不可用（目录形态不同，含 v3 残留） |

**必检结构项**（全部存在才算一个合格的 `WORKSPACE_ROOT`）：

```
<WORKSPACE_ROOT>/
├── pnpm-workspace.yaml
├── turbo.json
├── package.json
├── apps/
│   ├── agentskills-runtime/
│   │   ├── cjpm.toml
│   │   ├── .env
│   │   ├── src/app/
│   │   └── skills/
│   └── web-admin/
│       ├── package.json
│       └── src/
```

> `apps/pc-client` 对应 PC 客户端（旧名 `agentskills-runtime-pc`），`apps/miniapp`、`apps/harmonyos` 属规划/参考项，不列为必检。目录归属见 [design.md §1](../../../specs/UctooMonorepoWorkspace/design.md)。

### 2.3 可直接复制的检测命令

Git Bash（`D:/...` 换成候选根路径）：

```bash
ROOT="D:/UCT/projects/uctoo"
git -C "$ROOT" rev-parse --show-toplevel
git -C "$ROOT" remote -v
for p in pnpm-workspace.yaml turbo.json package.json \
         apps/agentskills-runtime/.env apps/agentskills-runtime/cjpm.toml \
         apps/agentskills-runtime/skills apps/agentskills-runtime/src/app \
         apps/web-admin/package.json apps/web-admin/src; do
  if [ -e "$ROOT/$p" ]; then echo "OK   $p"; else echo "MISS $p"; fi
done
```

PowerShell：

```powershell
$ROOT = 'D:\UCT\projects\uctoo'
git -C $ROOT remote -v
@('pnpm-workspace.yaml','turbo.json','package.json',
  'apps\agentskills-runtime\.env','apps\agentskills-runtime\cjpm.toml',
  'apps\agentskills-runtime\skills','apps\agentskills-runtime\src\app',
  'apps\web-admin\package.json','apps\web-admin\src') |
  ForEach-Object { '{0}  {1}' -f $(if (Test-Path (Join-Path $ROOT $_)) {'OK  '} else {'MISS'}), $_ }
```

### 2.4 判定与动作

| 检测结果 | 动作 |
|---|---|
| 找到一个结构完整的根 | 记为 `WORKSPACE_ROOT`（**绝对路径**），进 Step 2 |
| 找到多个候选（例如同时有 `projects\uctoo` 与另一份 clone） | **必须询问客户用哪一个**，不要按修改时间、路径"看起来像"自行挑 |
| 找不到 / 结构不全 / 只有 `agentskills-runtime` 单仓 / 只有 PC 客户端安装目录 | **必须停下询问客户提供源码根目录绝对路径**，不要猜、不要用默认路径、不要新建空目录顶替 |
| 客户暂时没有源码 | 给出 clone 命令并等待；**不要执行代码生成** |

**询问话术模板**（不要含糊地问"源码在哪"，要让对方一次能给全）：

> 我需要先确认二次开发的源码位置，才能把代码生成目录配正确，否则产物会落到错误的位置。
> 请提供 **UCToo 集成 monorepo 的仓库根目录绝对路径**（含 `pnpm-workspace.yaml` 的那一层，例如 `D:\UCT\projects\uctoo`）。
> 如果还没 clone：`git clone https://atomgit.com/UCToo/UCToo.git`，clone 完成后把本地路径告诉我。
> 若你用的是内部仓 / fork / 离线拷贝，也请直接给路径，我按目录结构校验即可。

> 拿到路径后**重新跑一次 2.3 的检测**，确认不是随口给的一个目录。

---

## 3. Step 2 — 推导三个根路径

设 `WORKSPACE_ROOT` 为客户确认的绝对路径，则：

| 代号 | 值 | 用途 |
|---|---|---|
| `WORKSPACE_ROOT` | 客户提供的绝对路径 | monorepo 根 |
| `RUNTIME_HOME` | `${WORKSPACE_ROOT}\apps\agentskills-runtime` | 所有 `cjpm run` 的工作目录、`.env` 所在目录、`src/app/`、`skills/`、`target/` 的父目录 |
| `WEB_ADMIN_ROOT` | `${WORKSPACE_ROOT}\apps\web-admin` | `crudweb` 的 Vue 产物根 |

三个根必须来自**同一个** `WORKSPACE_ROOT`。常见错误是把 runtime 和 web-admin 指到两份不同 clone 上（例如 runtime 在 `projects\uctoo`、web-admin 却指向旧 `uctoo-admin`），生成后前后端对不上。

---

## 4. Step 3 — 校准 `.env` 的路径项

文件：`${RUNTIME_HOME}\.env`

### 4.1 变量对照表（含源码依据）

| `.env` 键 | 读取位置 | 正确值 | 缺省行为 | 说明 |
|---|---|---|---|---|
| `WEB_CRUD_OUTPUT_DIR` | `src/app/tools/crudweb/crudweb.cj:129`、`WebCrudGenerator.cj:106` | `${WEB_ADMIN_ROOT}` | `./web-admin` | 唯一**直接决定** Web 产物落点的键；不配就落到 `cwd/web-admin`（多半是空目录） |
| `SKILL_INSTALL_PATH` | `src/app/main.cj:185/377/1086`、`src/skill/application/skill_package_manager.cj:44` | `${RUNTIME_HOME}\skills` | `${cwd}/skills` | 控制宿主**加载/安装**技能；`plugingen` 写死 `./skills`，两者必须指向同一目录，否则"生成了但加载不到" |
| `CODE_GEN_BASE_PATH` | `src/app/services/tool/CrudGenService.cj:74`、`PluginGenService.cj:228` | `${RUNTIME_HOME}` | `cwd` | 管理后台「生成 API / 生成插件」按钮的服务轨基础路径；源码拼 `${base}/src/app/...` 与 `${base}/skills/...`，**必须填 runtime 根，不是 monorepo 根** |
| `AGENTSKILLS_RUNTIME_HOME` | `src/utils/os.cj:58 resolveRuntimeRoot()` | `${RUNTIME_HOME}` | `cwd` | 定位 `target/release/bin/*.exe`（生成工具可执行体）；装到非标准位置或 PC 客户端托管时尤其要配 |

**`ENV_FILE_PATH`**（`src/app/services/uctoo/EnvFileService.cj:43`）：管理后台 `.env` 编辑接口的文件路径，缺省 `${cwd}/.env`。只要 Step 4 的 cwd 正确就不必配；确实要把 `.env` 放到别处时才配，且要保证宿主启动能从 `./.env` 或 `../.env` 读到它。

**不要动 `EXAMPLES_DIR`**：当前 `.env` 里虽有这一项，但 `src/**/*.cj` 中没有任何读取方，**它不是代码生成目录**，改它没有意义。

### 4.2 写入模板

把这四项集中到 `.env` 的「Web CRUD Generator Configuration」段附近（值换成实际路径）：

```dotenv
# ---- 二次开发代码生成路径（由 uctoo-dev-manual / 前置准备 SOP 校准）----
# 路径随本机 clone 位置变化；换机器 / 换仓库 / 换盘符必须重新核对
AGENTSKILLS_RUNTIME_HOME = <WORKSPACE_ROOT>\apps\agentskills-runtime
CODE_GEN_BASE_PATH      = <WORKSPACE_ROOT>\apps\agentskills-runtime
WEB_CRUD_OUTPUT_DIR     = <WORKSPACE_ROOT>\apps\web-admin
SKILL_INSTALL_PATH      = <WORKSPACE_ROOT>\apps\agentskills-runtime\skills
```

**格式注意**（来自 `src/config/config.cj:41` 的解析正则）：

- 键名只认 `[\w.]+`（字母/数字/下划线/点），等号两边可有空格；
- **值里不能出现 `#`**，否则会被当行内注释截断；
- 路径直接写，不要加引号（Windows 反斜杠可直接用，也可写成正斜杠 `D:/...`）；
- 不要用环境变量嵌套（如 `%ROOT%/...`、`$ROOT/...`），加载器不做展开。

### 4.3 生效时机

| 改动 | 生效方式 |
|---|---|
| 命令行直接跑 `cjpm run --skip-build --name ...` | 新进程会重新加载 `.env`，**重新执行生成命令即生效** |
| 宿主常驻进程（技能加载、`SKILL_INSTALL_PATH`、后台生成按钮） | **重启 runtime** 才刷新（启动装配期读取） |
| 管理后台改 `.env` 的接口 | 同样按 `getWorkingDirectory()/.env` 定位，cwd 不对会改错文件 |

> 修改前建议先备份 `.env`（含密钥，不要提交到仓库）。只改这四项路径，**不要顺手改 `orm_*` / 数据库 / 密钥项**。

---

## 5. Step 4 — 工作目录门禁（最容易漏）

所有生成命令**必须**在 `RUNTIME_HOME` 下执行：

```bash
cd "<WORKSPACE_ROOT>/apps/agentskills-runtime"
pwd     # 确认输出就是 RUNTIME_HOME
```

原因（`src/app/main.cj:1117`）：宿主只从 `./.env` 或 `../.env` 加载配置；`crudgen` 默认 `./src/app`、`plugingen` 写死 `./skills`。**在 monorepo 根或 `bin/` 目录启动，等于把产物写到错误的地方。**

> 独立发布的 runtime 包要求从 `bin/` 启动（cwd=bin），那是安装包场景；本 SOP 只针对**源码二次开发**场景，两者不要混用。

---

## 6. Step 5 — 生成前 dry-check

1. **先验配置**：读回 `.env` 四项，逐条确认是绝对路径、指向本仓库、目录真实存在。
2. **单表试跑**，不要一上来 `--all`：
   ```bash
   cjpm run --skip-build --name magic.app.tools.crudweb --run-args "--db uctoo --table entity"
   ```
   `crudweb` 启动会打印 `=== Using output directory from environment: <dir> ===`（`crudweb.cj:132`）——**以这行打印为准**，不是以手册里的默认值为准。
3. **核对产物真实落点**：
   - Web：`<WEB_ADMIN_ROOT>\src\views\database\uctoo\entity\` 下应有 `index.vue` 等 4 个组件，`src\store\models\uctoo\` 下应有 `entity.ts`；
   - 宿主：`${RUNTIME_HOME}\src\app\models\uctoo\...`；
   - 插件：`${RUNTIME_HOME}\skills\<插件名>\plugin.yaml`。
4. **通过后才批量生成**。若产物出现在旧 `uctoo-admin`、`web-admin\web\src` 或仓库根，立刻停，回 Step 3 检查 `WEB_CRUD_OUTPUT_DIR` 与 cwd。

---

## 7. 常见错误对照

| 症状 | 根因 | 修复 |
|---|---|---|
| 生成成功但仓库里 `git status` 没变化 | 产物落到另一份 clone / 旧 v3 目录 | 看 `Using output directory` 打印，回 Step 1/3 |
| 产物落在 `<runtime>\web-admin\src\...`（多出一层 `web-admin`） | `WEB_CRUD_OUTPUT_DIR` 未配，用了缺省 `./web-admin` | 配成 `${WEB_ADMIN_ROOT}` 并重启/重跑 |
| 页面找不到 `views/database`，跑去 `apps/miniapp` 瞎找 | 照旧手册的 `web/src/views` 路径找 | 现在已 web 提层，路径是 `apps/web-admin/src/views` |
| 插件生成了但宿主扫描不到 | `SKILL_INSTALL_PATH` 与 `./skills` 不是同一目录 | 两项对齐到 `${RUNTIME_HOME}\skills` |
| 后台点「生成插件」报找不到 exe | `AGENTSKILLS_RUNTIME_HOME` 未配且 cwd 不是 runtime 根 | 配该变量 + 重启宿主 |
| 改了 OS 环境变量但生成路径没变 | `.env` 覆盖系统环境变量（`config.cj:52`） | 改 `.env`，别改 OS 变量 |
| `crudweb` 重跑把前端二开冲掉 | Vue 产物**没有**保护区 | 见 [crudweb 手册](../tools/crudweb.md)：标准页保持干净，二开整份复制到新页 |

---

## 8. 交付检查清单

执行任何代码生成前逐项打勾：

- [ ] 已拿到客户明确提供的 `WORKSPACE_ROOT` 绝对路径（或已确认本机 clone 结构完整）
- [ ] 2.3 检测全部 `OK`，`git remote -v` 已记录（用于确认是哪套仓）
- [ ] `RUNTIME_HOME` / `WEB_ADMIN_ROOT` 由同一个 `WORKSPACE_ROOT` 推导，三者路径自洽
- [ ] `.env` 四项 `AGENTSKILLS_RUNTIME_HOME` / `CODE_GEN_BASE_PATH` / `WEB_CRUD_OUTPUT_DIR` / `SKILL_INSTALL_PATH` 已校准且目录存在（`.env` 已备份）
- [ ] 未改动 `EXAMPLES_DIR` / `orm_*` / 密钥项
- [ ] 所有命令的 cwd = `RUNTIME_HOME`（`pwd` 已核对）
- [ ] 单表试跑的 `Using output directory` 打印值与预期一致，产物落点已核对
- [ ] 宿主常驻进程已重启（若涉及技能加载 / 后台生成按钮）
- [ ] 改表结构后已跑 `loaddbinfo` 刷新 `db_info`

---

## 9. 参考

- 工程文档：[spec.md](../../../specs/UctooMonorepoWorkspace/spec.md)（目录选型 / workspace 映射）｜[design.md](../../../specs/UctooMonorepoWorkspace/design.md)（目标目录结构 / onboarding）｜[tasks.md](../../../specs/UctooMonorepoWorkspace/tasks.md)
- 工具手册：[loaddbinfo](../tools/loaddbinfo.md)｜[crudgen](../tools/crudgen.md)｜[crudweb](../tools/crudweb.md)｜[plugingen](../tools/plugingen.md)｜[pluginuninstall](../tools/pluginuninstall.md)
- 技能入口：[uctoo-dev-manual SKILL.md](../SKILL.md)
- 源码依据：`src/app/main.cj:1117`（.env 查找）｜`src/config/config.cj:33`（加载优先级）｜`src/app/tools/crudweb/crudweb.cj:129`、`WebCrudGenerator.cj:101`（Web 输出目录）｜`src/app/tools/crudgen/crudgen.cj:78`、`CrudGenerator.cj:354`（宿主输出目录）｜`src/plugin/tools/plugingen/PluginGenerator.cj:57`、`CrudPluginGenerator.cj:31`（`./skills`）｜`src/app/services/tool/{CrudGenService,PluginGenService}.cj`（`CODE_GEN_BASE_PATH`）｜`src/utils/os.cj:58`（`resolveRuntimeRoot`）｜`src/app/services/uctoo/EnvFileService.cj:42`（.env 编辑接口路径）
