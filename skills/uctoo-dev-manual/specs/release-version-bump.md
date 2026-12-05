# 发版版本信息修改索引

> 结论先行：**版本号唯一真相源是 `apps/agentskills-runtime/cjpm.toml` 的 `version`**。发版时按本文三张表逐项改完，再跑 `node scripts/check-versions.mjs`（全绿才算齐）。
>
> 最大的坑：`check-versions.mjs` **只校验 monorepo 根级版本，不覆盖四语言 SDK 里硬编码的 `RUNTIME_VERSION`，也不覆盖 PC 客户端自己的版本线**。v0.0.32 发版时正是在 SDK 里漏改了 5 处（详见 §5）。所以脚本全绿 ≠ 改完，SDK 那组与 PC 那组必须单独核对。
>
> 本文基于 v0.0.32（runtime）与 v0.1.3（PC 客户端）两次发版实测（2026-12-04）整理，路径相对仓库根 `D:\UCT\projects\uctoo`。
>
> **三条独立版本线**，发版时先确认自己在改哪条：
>
> | 版本线 | 真相源 | 本索引章节 |
> |--------|--------|-----------|
> | runtime `0.0.x` | `apps/agentskills-runtime/cjpm.toml` | §2.1 ~ §2.4 |
> | web-admin `0.0.x` | 真跟随 runtime，随 runtime 发版 | §2.2 |
> | PC 客户端 `0.1.x` | `apps/pc-client/package.json` | §2.5 |
> | 发行版号 `4.x` | `release/manifest.json` 的 `release` | 不随组件递增 |

---

## 1. 三类处理，先分清再动手

| 类别 | 含义 | 谁来改 |
|------|------|--------|
| **A. 真相源 + 跟随项** | 静态文案/常量，写死在仓库里 | **人工逐处改**，见 §2 |
| **B. 出包产物** | 打包脚本 `package_release` 生成/覆盖 | **不手填**，出包时脚本自动写，见 §3 |
| **C. 历史记录** | changelog / 旧 release-notes / README 历史示例 | **禁止改**，见 §4 |

一个版本号是否要改，判断标准是：**它描述的是"当前版本"还是"过去某个版本"**。前者必须跟，后者必须留。

---

## 2. A 类：需要人工逐处改的位置（共 12 处）

### 2.1 核心真相源（1 处）

| # | 文件 | 定位 | 说明 |
|---|------|------|------|
| 1 | `apps/agentskills-runtime/cjpm.toml` | `version = "x.y.z"` | **唯一真相源**，先改这里，其余全部向它对齐 |

### 2.2 monorepo 根级（被 `check-versions.mjs` 覆盖，5 处）

| # | 文件 | 定位 | 与真相源的关系 |
|---|------|------|----------------|
| 2 | `apps/agentskills-runtime/package.json` | `version` + description 里的 README 徽章 URL `badge/version-x.y.z` | 跟随 runtime；**徽章 URL 容易漏**，不改会在 README 显示旧号 |
| 3 | `apps/web-admin/package.json` | `version` | 真跟随 runtime（manifest 里 `follows: "runtime"`） |
| 4 | `release/manifest.json` | `components.runtime.version/tag`、`components.web-admin.version/tag`、`compatibility.*`、`releases[].tags/body/assets` | 发行版号 `release` 与 pc-client 是**独立版本线**，不要顺手改 |
| 5 | `sdk/javascript/package.json` | `runtime.version`（不是顶层 `version`！） | JS SDK 运行时版本，顶层 `version` 是 SDK 自身版本，不改 |
| 6 | `apps/pc-client/package.json` | `version` | 独立版本线，仅在 pc-client 自身发版时改（详见 §2.5） |

> #6 只有在 PC 客户端发版时才动，runtime 发版**不改**。

### 2.5 PC 客户端独立版本线（PC 自身发版时改，6 处）

PC 客户端有自己的版本线（`0.1.x`），与 runtime（`0.0.x`）、发行版号（`4.x`）三者独立。改 PC 版本时这套要一起改：

| # | 文件 | 定位 | 备注 |
|---|------|------|------|
| 6a | `apps/pc-client/package.json` | `version` | **PC 版本唯一真相源**；`app.getVersion()` 与 electron-builder 的 `${version}` 都读它 |
| 6b | `apps/pc-client/README.md` | 「当前版本 **x.y.z**」+ 「tag `vx.y.z` 等」两处 | 中文 |
| 6c | `apps/pc-client/README_EN.md` | 同上两处 | 英文，**与中文版逐字对应，别只改一份** |
| 6d | `release/manifest.json` | `components.pc-client.version` + `.tag` | 组件登记 |
| 6e | `release/manifest.json` | `compatibility[].pcClient` | 兼容矩阵 |
| 6f | `release/manifest.json` | PC 归档 release 条目的 `tags` / `body` / `assets` | **附件名带版本号**（`...-0.1.3-Installer.exe` 等），不改会指向不存在的文件 |

**PC 发版另需三件事**（版本号之外）：

1. **重出 runtime tar.gz**：`prebuild-sync.ps1` 只同步**已构建产物**，不替你构建。仓库 `apps/agentskills-runtime/release/` 的 tar.gz 若还是旧包，内嵌的就是旧 runtime。
2. **新写 `apps/pc-client/release/release-notes-<版本>.md`**：manifest 的 `assets` 会引用它，缺文件则发布链断。参照上一版格式。
3. **产物落 `release/<版本>/`**：`electron-builder.json` 的 `directories.output: "release/${version}"` 自动展开，无需手工建目录。

> PC 客户端的**内嵌 runtime / web-admin 版本**由 `prebuild-sync.ps1` + `build-web-admin.ps1` 同步，不写在 PC 的版本号里；核对时看 `resources/runtime/SYNCED_VERSION` 与 `resources/web-admin/WEB-ADMIN-MANIFEST.json` 的 `sourcePackageVersion`。

### 2.3 四语言 SDK 硬编码（`check-versions.mjs` 盲区，5 处）

**这组是本索引存在的主要原因**——脚本查不到，必须人工 grep。

| # | 文件 | 定位 | 改法 |
|---|------|------|------|
| 7 | `sdk/php/composer.json` | `extra.runtime.version` | PHP 的版本真相源；`src/AgentSkills/functions.php` / `sdk/php/verify-config.php` 都读它 |
| 8 | `sdk/php/src/AgentSkills/RuntimeManager.php` | `private const RUNTIME_VERSION = 'x.y.z'` | 单引号 |
| 9 | `sdk/java/src/main/java/com/opencangjie/skills/RuntimeManager.java` | `private static final String RUNTIME_VERSION = "x.y.z"` | — |
| 10 | `sdk/python/src/agent_skills/__init__.py` | `RUNTIME_VERSION = "x.y.z"` | 顶层 `version = "0.0.4"` 是 SDK 自身版本，不改 |
| 11 | `sdk/java/README.md` | 示例代码 `runtime.downloadRuntime("x.y.z")` | 只此一处示例，其他 README 的 `--runtime-version 0.0.20` 是历史示例，见 §4 |

> **JS SDK 为什么只有一处**：`sdk/javascript/src/index.ts:16` 与 `scripts/runtime.js:15` 都从 `package.json` 的 `runtime.version` 读取，没有硬编码常量。Java / PHP / Python 则是硬编码，改完常量才生效。

### 2.4 校验补充（1 条命令）

| # | 动作 |
|---|------|
| 12 | `node scripts/check-versions.mjs` —— 20/20 才算齐；不通过先看它报的具体文件名 |

---

## 3. B 类：出包时脚本自动覆盖（不要手填）

| 文件 | 说明 |
|------|------|
| `apps/agentskills-runtime/release/VERSION` | 打包脚本会重写 `build date` 为真实出包时间；手填的时间会被覆盖 |
| `apps/agentskills-runtime/release/SHA256SUMS` | **必须在出包后重算**。`package_release` 写的是 `target/release/` 那份（注意：那是**全量依赖清单**，几千行，不是发布资产清单），仓库 `release/` 这份三行清单是人工维护的，tar.gz 的哈希只有真出包后才能算对 |
| `apps/agentskills-runtime/release/agentskills-runtime-win-x64.tar.gz` | 产物本身，不要手工造 |
| `apps/pc-client/release/<版本>/` 整个目录 | electron-builder 的 `directories.output: "release/${version}"` 自动展开，**无需手工建** |
| `apps/pc-client/release/<版本>/SHA256SUMS` | **必须生成**，manifest 的 `assets` 列了它。electron-builder **不会**自动产出，要自己 `sha256sum` |

> **v0.0.32 / v0.1.3 实测教训（同一个坑踩了两次）**：出包后人工维护的 `SHA256SUMS` 没刷新。runtime 侧是 tar.gz 行留着旧包哈希（`c46007ec…`，新包实为 `78f2a9c1…`），`sha256sum -c` 直接 FAILED；PC 侧是整个 `SHA256SUMS` 缺失（0.1.2 目录里有，0.1.3 目录里没有）。**清单不刷新等于没发布**——下游按哈希校验会直接拒绝。
>
> 出包后必跑：
>
> ```bash
> # runtime 发布资产
> cd apps/agentskills-runtime/release && sha256sum release-notes-*.md VERSION *.tar.gz > SHA256SUMS && sha256sum -c SHA256SUMS
> ```
>
> PC 侧清单（在 `release/<版本>/` 内执行，产物用裸文件名、release-notes 用 `../` 相对路径，这样 `sha256sum -c` 能全项通过）：
>
> ```bash
> cd apps/pc-client/release/<版本>
> sha256sum *-Installer.exe *-Portable.exe *.blockmap latest.yml > SHA256SUMS
> echo "<release-notes 哈希>  ../release-notes-<版本>.md" >> SHA256SUMS
> sha256sum -c SHA256SUMS
> ```
>
> **历史目录别去修**：`release/0.1.2/SHA256SUMS`（2026-11-08 生成）与 0.1.2 目录实际产物已不一致（当时漏出 Portable.exe、release-notes 也不在该目录内），属归档遗留，不要回改——回改等于篡改历史发布记录。新版本只需保证自己的清单自洽。
>
> **清单含 release-notes 的哈希 ⇒ 有顺序依赖**：release-notes 定稿（回填核对结果）**之后**才能生成清单；先出清单再改文档，清单立刻失效。本轮复核时实测踩到过一次，`sha256sum -c` 报 `../release-notes-0.1.3.md: FAILED`。
>
> **⚠️ 重出包后要刷新的不止清单（v0.1.3 实测）**：重出包后，下列三处都要同步刷新，缺一处就自相矛盾：
>
> | # | 位置 | 刷什么 | 为什么会变 |
> |---|------|--------|-----------|
> | 1 | `release/<版本>/SHA256SUMS` | 四个产物的 sha256 + release-notes 行 | 产物重出 ⇒ 哈希变；release-notes 改过 ⇒ 其行也变 |
> | 2 | release-notes 的《构建产物核对》与《构建产物清单》表 | 体积字节数、sha512 前缀、sha256 前缀 | 产物重出 ⇒ 数值变 |
> | 3 | release-notes 里的 web-admin 指纹 `sourceIndexSha256` | 重新构建前端后指纹会变（实测 `23dbbce7…` → `04836ef1…`） | `dist/index.html` 变了 |
>
> **判据**：release-notes 里的每个数值都要能在磁盘上复算出来。复核脚本化的做法是 `sha256sum -c` + 逐个 `stat -c '%s'` 与文档比对。
>
> **⚠️ 别把归因搞错（v0.1.3 踩过的坑）**：安装包字节变化的根因要查**打包输入**（`dist/` + `resources/`），而不是猜"打包不确定性"：
>
> - **`release/` 目录不在安装包内** —— electron-builder 的 `files` 只有 `dist/**` + `dist-electron/**`，`extraResources` 只有 `resources/*`。所以改 release-notes 只影响**清单与文档**，**不影响安装包**。
> - **web-admin 重建一定改变安装包** —— `apps/web-admin/config/vite.config.base.ts` 注入 `__WEB_BUILD_TIME__`，`src/components/footer/index.vue` 的页脚要显示构建时间（用途：区分"独立运行的 web"与"PC 内嵌的 web"是否同一次构建）。前端一重建，`dist/index.html` 指纹就变 ⇒ 安装包必变。**这是设计使然，不是打包不确定性。**
> - 定位方法：比对 `apps/web-admin/dist/index.html` 的 sha256 与 `WEB-ADMIN-MANIFEST.json` 的 `sourceIndexSha256`，再从 `dist/assets/*.js` 里搜出 `__WEB_BUILD_TIME__` 的实际值。
>
> **已有工具**：`apps/pc-client/scripts/verify_pc_release.py`（只读，18 项检查）把上述判据全部脚本化——清单自洽、latest.yml↔安装包 sha512/size、内嵌 runtime↔发布包 sha256、内嵌 web-admin 指纹三方一致、asar 内版本号与 integrity、release-notes 记录的体积与磁盘一致、版本口径四处一致、SQL 种子三件套。PC 每次重出包后直接跑：
>
> ```bash
> python apps/pc-client/scripts/verify_pc_release.py --version 0.1.3
> ```

---

## 4. C 类：禁止改的历史记录

| 位置 | 例子 | 为什么不能改 |
|------|------|--------------|
| `sdk/javascript/CHANGELOG.md` | `## [0.0.31] - 2026-02-20` | 历史版本条目，改了就篡改发布史 |
| `apps/agentskills-runtime/release/release-notes-*.md` | v0.0.31 及各版 release-notes 正文 | 历史发布说明 |
| v0.0.32 的 release-notes | 「上一版 v0.0.31」「从 v0.0.31 升级」 | 描述的是升级来源，必须保留 |
| 各语言 README 的示例命令 | `--runtime-version 0.0.20`、`0.0.16`、`0.0.25` | 展示的是历史可用版本，不是当前版本声明 |

**判别口诀**：grep 到 `0.0.31` 不要无脑替换。先看它在不在 changelog / release-notes / README 示例里——是就留，不是就改。

---

## 5. 发版操作 SOP（照着走一遍）

```bash
# 0. 确认当前版本
grep -n 'version' apps/agentskills-runtime/cjpm.toml | head -3

# 1. 改 §2.1 + §2.2 根级文件（真相源先行）

# 2. 改 §2.3 SDK 硬编码 5 处（check-versions 不覆盖，务必手工）

# 3. 全仓自查旧版本号残留（排除历史记录目录）
grep -rn 'x.y.z(旧号)' apps/agentskills-runtime/sdk apps/agentskills-runtime/cjpm.toml \
  apps/agentskills-runtime/package.json apps/web-admin/package.json release/manifest.json \
  | grep -v CHANGELOG.md

# 4. 一致性校验（根级 20 项）
node scripts/check-versions.mjs

# 5. 撰写 release/release-notes-x.y.z.md（参照上一版格式）

# 6. 出包（用户独立 cmd 执行，AI 禁跑仓颉编译）
#    runtime 先出 → PC 客户端后出（PC 依赖 runtime 的 tar.gz）

# 7. ★ 出包后刷新人工维护的清单（漏这步 = 没发布，见 §3）
#    ⚠️ 顺序：release-notes 定稿后再生成清单。清单里含 release-notes 的哈希，
#    先出清单后改文档 → 哈希立即失效（sha256sum -c 会 FAILED）
#    runtime 侧
cd apps/agentskills-runtime/release
sha256sum release-notes-*.md VERSION *.tar.gz > SHA256SUMS && sha256sum -c SHA256SUMS
#    PC 侧
cd ../../pc-client/release/<版本>
sha256sum *-Installer.exe *-Portable.exe *.blockmap latest.yml > SHA256SUMS
echo "<release-notes 哈希>  ../release-notes-<版本>.md" >> SHA256SUMS
sha256sum -c SHA256SUMS

# 8. 复核产物一致性（照 release-notes 的「构建产物核对」清单逐项验）
```

**两次实测的教训**：

- **v0.0.32**：第 1、4 步都做了且 20/20 通过，但漏了第 2 步，SDK 里 5 处 `0.0.31` 残留到发版前才补。→ 第 2 步不可省。
- **v0.0.32 + v0.1.3**：第 7 步被漏掉两次——runtime 侧 tar.gz 行留着旧包哈希（`sha256sum -c` FAILED），PC 侧整个 `SHA256SUMS` 缺失。→ **第 7 步是发版的最后一道关口，不可省**。

---

## 6. 校验脚本覆盖范围速查

| 校验项 | `check-versions.mjs` 是否覆盖 |
|--------|------------------------------|
| `cjpm.toml` ↔ manifest.runtime | ✅ |
| `web-admin/package.json` ↔ manifest.web-admin | ✅ |
| `agentskills-runtime/package.json` ↔ manifest.runtime | ✅ |
| `pc-client/package.json` ↔ manifest.pc-client | ✅ |
| `miniapp/package.json` ↔ manifest.miniapp | ✅ |
| manifest 内 tag = v + version、web-admin follows runtime | ✅ |
| 自动更新地址（electron-builder / updater / README） | ✅ |
| **SDK 硬编码 `RUNTIME_VERSION`（java/php/python）** | ❌ **盲区，人工核对** |
| `sdk/php/composer.json` / `sdk/javascript/package.json` 的 runtime.version | ❌ 盲区 |
| **PC 客户端的 README 双份版本号** | ❌ 盲区 |
| **manifest 里 PC 归档条目的附件名（带版本号）** | ❌ 盲区 |
| `release/VERSION` / `SHA256SUMS` | ❌ 出包产物，靠 `sha256sum -c` 单独校验 |

> 脚本源码：`scripts/check-versions.mjs`（只读、不构建、不写文件；失败以退出码 1 结束）。
>
> **盲区小结**：脚本管的是「根级 JSON 之间是否自洽」，管不了「同一版本号散落在多少个非 JSON 文件里」。SDK 常量、PC README、manifest 附件名这三类都是文本散落，只能人工 grep。
