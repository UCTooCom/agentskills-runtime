# 插件轻量化方案研究文档

> **工程 ID**: plugin-lightweight
> **研究日期**: 2026-11-03
> **状态**: Draft
> **关联工程**: `.codeartsdoer/specs/plugin-system`（插件系统主干）、`plugin-system-enhancement`（插件系统增强）
> **前置阅读**: `.codeartsdoer/specs/plugin-system/research.md`、`spec.md`、`design.md`（v3.3）

---

# 用户原始需求

请在以下约束下研究和制定插件轻量化方案：

1. **开发体验不变**：插件开发者依然可以沿用 `src/plugin/tools/plugingen` 确定性代码生成工具生成插件脚手架，在插件目录中进行仓颉代码的技能融合插件开发，即仓颉插件源代码包含在各个技能目录中（`skills/{name}/scripts/cj/`）。
2. **编译位置不变**：插件的编译依然在各个插件目录中完成（独立 `cjpm.toml` + `cjpm build`）。
3. **运行时依赖复用**：插件的依赖最好可以复用 runtime 的依赖库，`D:\UCT\projects\uctoo\apps\agentskills-runtime\libs` 目录中有 fountain、json4cj、yaml4cj 等全部依赖。插件编译出的二进制产物只发布此二进制，不携带依赖。
4. **运行时路径复用**：插件的仓颉发布物运行时可以依赖 runtime 发布物中的所有依赖。`D:\users\patrick\AppData\Roaming\agentskills-runtime-pc` 是 runtime 的 PC 客户端安装后的目录。
5. **独有依赖处理**：插件独有的仓颉依赖，可以考虑在编译期复制进 runtime 的 lib 库；如果可以利用文件系统的一些机制（如 Windows 硬链接、符号链接而不用复制依赖本身），那也可以接受。
6. **安装/卸载期处理**：利用插件安装和卸载的过程将依赖或者插件的二进制发布物复制到合理的位置，以解决依赖问题也可以接受。

- **目标**：让插件发布包"瘦身"——不再携带宿主已有的依赖 DLL/.a 文件，插件二进制可独立存放，运行时从宿主安装目录加载依赖。
- **范围（In Scope）**：L3 进程隔离轨（mode=process，cordis-cj）和 L2 动态库轨（mode=sync，PackageInfo.load）的轻量化。
- **非范围（Out of Scope）**：L1 内嵌轨（与宿主编译期绑定，不在轻量化讨论范畴）、插件市场、WASM 沙箱插件。
- **关键约束**：
  - 仓颉 `cjpm` 编译期依赖解析机制（必须声明所有依赖才能通过编译）
  - Windows 动态库 DLL 搜索顺序（DLL Search Order）
  - `--dy-std` 编译选项对动态库符号链接行为的影响
  - PC 客户端安装目录结构不能被破坏性改动

---

# 研究结果

## 一、现状与定位

### 1.1 当前插件系统已落地三轨并存

| 轨 | mode | 编译产物 | 加载方式 | 已落地状态 |
|----|------|---------|---------|-----------|
| L1 内嵌轨 | sync | 无独立产物（随宿主编译） | ClassTypeInfo.get + 反射发现 | ✅ 阶段一完成 |
| L2 动态库轨 | sync | `libskill_{name}.so/.dll` | `PackageInfo.load()` 运行时热加载 | ✅ 阶段三完成（原型） |
| L3 进程隔离轨 | process | `skill_{name}.exe` | cordis-cj stdio JSON-RPC 独立进程 | ✅ 阶段四完成（codelabs 插件全链路） |

### 1.2 当前插件编译依赖膨胀问题

以 `skills/entity/cjpm.toml` 为例（L2 动态库轨），依赖了 **23 个包**：

```toml
[dependencies]
plugin_spi = { path = "../../libs/plugin-spi" }
f_orm = { path = "../../libs/fountain/f_orm" }
f_data = { path = "../../libs/fountain/f_data" }
f_base = { path = "../../libs/fountain/f_base" }
f_bean = { path = "../../libs/fountain/f_bean" }
# ... 还有 18 个 fountain 子包
charset4cj = { path = "../../libs/charset4cj" }
json4cj = { path = "../../libs/json4cj" }
magic = { path = "../../" }  # ⚠️ 依赖宿主 magic 包
```

以 `skills/codelabs/cjpm.toml` 为例（L3 进程隔离轨），依赖了 **4 个包**：

```toml
[dependencies]
"ystyle::cordis_plugin" = { path = "../../libs/cordis-cj/cordis_plugin" }
"ystyle::cordis_core" = { path = "../../libs/cordis-cj/cordis_core" }
"jsonvalue" = { path = "../../libs/jsonvalue" }
"ystyle::jsonrpc" = { path = "../../libs/jsonrpc" }
```

**对比可见**：L3 轨依赖极少（只依赖 cordis-cj 协议层），而 L2 轨依赖极重（需要完整 fountain + 宿主 magic 包）。

### 1.3 本工程定位

本工程是插件系统主干（`.codeartsdoer/specs/plugin-system`）的**后续增强工程**——插件系统已完成 L1→L3 三轨并存的架构建设，轻量化是"让插件可交付成本降低"的**工程效率优化**，不推翻任何已落地架构。

**定位**：插件系统 v3.3 的 **v3.4 增量优化**。

---

## 二、PC 客户端运行时依赖结构深度分析

### 2.1 安装目录完整结构

```
D:\users\patrick\AppData\Roaming\agentskills-runtime-pc\runtime\win-x64\release\
├── bin/                          ← 所有 DLL 都在这里
│   ├── agentskills-runtime.exe
│   ├── libcangjie-runtime.dll
│   ├── libcangjie-std-*.dll     ← 仓颉标准库（20+ 个 DLL）
│   ├── libf_*.dll               ← fountain 框架（30+ 个 DLL）
│   ├── libplugin_spi.dll        ← plugin-spi
│   ├── libjson4cj.dll
│   ├── libyaml4cj.dll
│   ├── libjwt4cj.dll
│   ├── libcommonmark4cj.dll
│   ├── libcharset4cj.dll
│   ├── libzip4cj.dll
│   ├── libcos.dll / libcos.http.dll / ...
│   ├── libmagic.*.dll → libmagic.*.a  ← magic 宿主（同时有 .dll 和 .a）
│   └── ... 其他所有第三方库 DLL
│
├── activemq4cj/                  ← 第三方库子目录（同时有 .cjo + .a + .dll）
├── f_aspect/, f_base/, f_bean/   ← fountain 各子包独立目录
├── magic/, magic/agent/, ...     ← magic 宿主各子包独立目录
├── cordis_core@ystyle/
├── cordis_host@ystyle/
├── jsonrpc@ystyle/
├── jsonvalue/
└── ... 约 30+ 个库子目录
```

### 2.2 关键发现：所有 DLL 已集中到 `bin/` 目录

PC 客户端安装后，**所有运行时依赖的 .dll 文件都被收集到 `bin/` 目录下**，包括：

| 类别 | DLL 数量 | 前缀示例 |
|------|---------|---------|
| 仓颉标准库 | ~60 | `libcangjie-std-*` |
| fountain 框架 | ~40 | `libf_*` |
| plugin-spi | 1 | `libplugin_spi.dll` |
| magic 宿主 | ~140 | `libmagic.*.dll` |
| 第三方库 | ~30 | `libjson4cj.dll`, `libyaml4cj.dll`, `libjwt4cj.dll` 等 |
| 原生 C 库 | ~10 | `libcrypto-3.dll`, `libssl-3.dll`, `libffi-8.dll` 等 |

**总 DLL 数：约 280+ 个**，全部在 `bin/` 平铺存放。

### 2.3 开发时 vs 运行时的依赖解析差异

| 阶段 | 依赖解析机制 | 路径来源 |
|------|-------------|---------|
| **编译期**（cjpm build） | `cjpm.toml` `[dependencies]` 声明 → 源码编译 → `.a` 静态链接 + `.cjo` 中间产物 | `libs/` 开发目录源码路径 |
| **L2 动态库运行时** | `PackageInfo.load("libskill_entity")` → Windows DLL 搜索顺序 | 受 `--dy-std` 影响，动态链接的 DLL 从宿主指定路径加载 |
| **L3 进程运行时** | 子进程启动时由 OS DLL 搜索顺序加载 | 子进程工作目录 + PATH + System32 |

### 2.4 Windows DLL 搜索顺序

Windows 默认 DLL 搜索顺序（从高到低）：
1. 可执行文件所在目录（**最高优先级**）
2. 系统目录（`System32`）
3. 16-bit 系统目录
4. Windows 目录
5. 当前工作目录（CWD）
6. PATH 环境变量目录

**关键洞察**：如果插件二进制（`.dll` / `.exe`）能被放置到宿主安装目录的 `bin/` 下，OS 会自动从同一目录加载所有依赖 DLL。但这有一个问题——`bin/` 是宿主的，插件二进制可能与宿主命名冲突。

### 2.5 子目录中的 `.a` 静态库和 `.cjo` 中间产物

PC 客户端安装目录的库子目录（如 `f_aspect/`, `f_base/`, `magic/`）中存放的是：
- `.cjo`：仓颉字节码中间产物
- `.a`：静态库（Windows 下实为 `.lib`，cjpm 统一叫 `.a`）

这些**开发/编译期产物在运行时不参与加载**，运行时只需要 `bin/` 下的 `.dll` 文件。

---

## 三、核心问题分析：为什么当前插件发布包会携带重复依赖

### 3.1 问题根源 1：`--dy-std` 编译选项的副作用

仓颉动态库编译必须加 `--dy-std` 选项（见 spec.md §0.2 限制 #4），它让动态库使用**动态链接的标准库**而非静态链接。这本来是为了解决"多个 .so 同时加载重复包含标准库符号"的冲突问题。

但 `--dy-std` 带来的副作用是：**动态库运行时需要从指定路径加载标准库 DLL**。如果这个路径没有正确指向宿主安装目录的 `bin/`，插件就会因找不到依赖 DLL 而启动失败。

### 3.2 问题根源 2：L2 动态库轨的 `PackageInfo.load` 加载路径

`PackageInfo.load("libskill_entity")` 会尝试在宿主进程的 DLL 搜索路径中找这个动态库。但动态库内部依赖的 fountain DLL（如 `libf_orm.dll`）也需要被加载——OS 会去搜索这些依赖 DLL。如果插件动态库和它的依赖 DLL 不在同一目录，且 PATH 中没有包含依赖目录，就会加载失败。

### 3.3 问题根源 3：L3 进程隔离轨的独立进程搜索路径

L3 插件是独立子进程（`.exe`），启动时的 DLL 搜索顺序独立于宿主进程。它的可执行文件在 `skills/codelabs/target/release/bin/skill_codelabs.exe`，而它依赖的 `cordis_core`、`jsonvalue` 等 DLL 也需要被 OS 找到。

**当前落地方案**：L3 插件的发布包**必须**把 `bin/` 目录下的所有依赖 DLL 一起带上，或者把插件 exe 放到 `bin/` 目录下（但这样宿主进程和插件进程混在一起）。

### 3.4 问题根源 4：开发期 vs 发布期的依赖库来源

| 环节 | fountain 来源 | plugin-spi 来源 | magic 宿主来源 |
|------|-------------|----------------|---------------|
| 开发时 cjpm build | `libs/fountain/f_orm/` 源码 | `libs/plugin-spi/` 源码 | 宿主 `src/` 源码 |
| 编译产物 | `.a` + `.cjo` | `.a` + `.cjo` | `.a` + `.cjo` |
| PC 客户端运行时 | `bin/libf_orm.dll` | `bin/libplugin_spi.dll` | `bin/libmagic.*.dll` |
| 插件独立发布包 | ❌ 必须携带 | ❌ 必须携带 | ❌ 必须携带 |

**核心矛盾**：插件在开发时用源码编译，发布时却需要运行时的预编译 DLL；这两个环境之间没有"发布时自动裁剪依赖"的机制。

---

## 四、已有可复用基础设施盘点

### 4.1 插件发现与加载基础设施

| 组件 | 位置 | 能复用什么 |
|------|------|-----------|
| PluginDiscoveryService | `src/plugin/plugin_discovery_service.cj` | 自动扫描 skills 目录发现 plugin.yaml |
| CordisHostManager | `src/plugin/cordis_host_manager.cj` | L3 进程生命周期管理、reconcile 循环 |
| PluginDylibLoader | `src/plugin/plugin_dylib_loader.cj` | L2 动态库加载 |
| PluginManifestEntry | `src/plugin/plugin_manifest_entry.cj` | plugin.yaml 解析 |
| PackageInfo.load() | 仓颉标准库 `std.reflect` | 跨平台动态库加载 |
| DLL 搜索路径配置 | Windows `SetDllDirectory()` | 运行时添加额外 DLL 搜索目录 |

### 4.2 构建与发布基础设施

| 组件 | 位置 | 能复用什么 |
|------|------|-----------|
| plugingen | `src/plugin/tools/plugingen/` | 确定性代码生成（脚手架生成） |
| pluginuninstall | `src/plugin/tools/pluginuninstall/` | 对称的卸载工具 |
| package_release | `src/scripts/package_release/` | 发布包打包脚本 |
| `build.cj` pre-build 钩子 | 根目录 | 编译前同步/处理 |
| `cjpm build` `[bin-dependencies]` | cjpm.toml | 目标平台特定的运行时依赖路径配置 |

### 4.3 安装/卸载生命周期基础设施

| 组件 | 位置 | 能复用什么 |
|------|------|-----------|
| PluginSyncBridge | `src/plugin/plugin_sync_bridge.cj` | 插件状态↔agent_skills 表同步 |
| SchedulerEngine | `src/app/services/crontab/` | 可用于延迟清理或资源管理 |
| 宿主启动 hook | CordisHostManager.reconcile() | 宿主启动时加载插件 |

### 4.4 PC 客户端安装目录结构

| 路径 | 能复用什么 |
|------|-----------|
| `runtime/win-x64/release/bin/` | 所有运行时 DLL 已集中放置 |
| `.pc-integrity.json` | 文件完整性校验 |
| `runtime/win-x64/release/skills/{name}/` | 插件存放位置（待确认） |

---

## 五、能力缺口分析

| 缺口 | 现状 | 待建 | 复用/新建 |
|------|------|------|-----------|
| 发布包轻量化裁剪 | package_release 把整个 target 目录打包 | 打包时只收集插件二进制（exe/dll），不收集依赖 DLL | 改造 package_release → 新建裁剪规则 |
| 运行时 DLL 搜索路径 | L3 插件 exe 在 skills/ 子目录，OS 默认搜不到 bin/ 下的依赖 DLL | 启动时设置 DLL 搜索目录（SetDllDirectory）或把 exe 放到 bin/ | 新建 CordisHostManager 增强 |
| 独有依赖处理 | 插件独有的 cjpm 依赖无差异化机制 | 编译/发布期识别独有依赖，安装期复制到 runtime 目录 | 新建独有依赖识别 + 安装期钩子 |
| 文件链接机制 | Windows 硬链接/符号链接未被利用 | 评估并实现依赖的硬链接/符号链接替代复制 | Spike 验证后新建 |
| 编译期与运行时依赖路径桥接 | `cjpm.toml` 只能声明开发期源码路径 | 新增"运行时依赖路径"声明，让 cjpm 知道哪些依赖在运行时已有 | 新建 cjpm 后处理脚本（或 package_release 增强） |
| 卸载时独有依赖清理 | pluginuninstall 未处理独有依赖 | 卸载时清理安装期复制的独有依赖 | 改造 pluginuninstall |
| 插件二进制与宿主隔离 | 所有 DLL 都平铺在 bin/ 下 | 插件二进制放到 `bin/plugins/{name}/` 子目录，配合 DLL 搜索路径 | 新建目录结构约定 |

---

## 六、推荐工程方案

### 6.1 总体形态

**"编译期全依赖编译 + 发布期极简裁剪 + 安装期运行时路径桥接"** 的三阶段方案。

核心思想：
- **编译期**：插件完整声明所有 cjpm 依赖（包括 fountain、plugin-spi 等），确保 `cjpm build` 通过——这是仓颉编译模型的硬约束。
- **发布期**：发布包只包含插件自己的二进制产物（L2: `libskill_{name}.dll`，L3: `skill_{name}.exe`），**不**携带依赖 DLL。
- **安装期**：插件运行时需要的依赖 DLL 已经在宿主安装目录的 `bin/` 下；通过**精确的 DLL 搜索路径配置**让 OS 能找到它们。插件独有的依赖通过"安装时复制/链接"处理。

### 6.2 方案详细对比

#### 方案 A：DLL 搜索路径增强（推荐主方案）

**原理**：Windows 提供 `SetDllDirectory()` API，可以在运行时向 OS 添加额外的 DLL 搜索目录。

**L3 进程轨**：
1. CordisHostManager 在启动插件子进程**之前**，将宿主安装目录的 `bin/` 路径设置到子进程的 PATH 环境变量中，或者在启动后立即调用 `SetDllDirectory()`。
2. 插件子进程启动时，OS 先查自身 exe 所在目录，再查 PATH 中的宿主 bin/，所有依赖 DLL 都能找到。

**L2 动态库轨**：
1. 宿主进程在调用 `PackageInfo.load()` **之前**，已在启动阶段设置过 `SetDllDirectory(宿主bin路径)`。
2. PackageInfo.load 加载插件动态库时，它内部的依赖 DLL 自动从宿主 bin/ 加载。

**优点**：
- 实现简单，只需在 CordisHostManager 和 PluginDylibLoader 各加几行代码
- 不破坏现有目录结构和编译流程
- 发布包真·零依赖（只有一个 exe/dll）

**风险**：
- `SetDllDirectory()` 在 Windows 上会禁用安全搜索模式（Safe DLL Search Mode），理论上存在 DLL 劫持风险——缓解措施是**精确指定完整路径**而非通配
- 仓颉/LLVM 编译器是否自动生成 `DllMain` 调用 `SetDllDirectory` 待验证——可能需要编译后用 post-build 脚本注入

#### 方案 B：插件二进制放入宿主 bin/（备选方案）

**原理**：把插件的 exe/dll 直接放到宿主安装目录的 `bin/` 下。

**L3 进程轨**：`bin/skill_codelabs.exe` 启动时，OS 先在自身目录（即 bin/）找依赖 DLL → 全部命中 → 零配置。

**优点**：最彻底地利用 Windows DLL 搜索顺序（同目录最高优先级）。

**缺点**：
- 宿主 bin/ 目录会被越来越多的插件二进制污染
- 插件命名可能与宿主冲突
- 宿主升级时可能误删插件二进制（安装器覆盖行为需确认）
- 需要在 plugin.yaml 中新增一个 `installDir` 字段，pluginuninstall 需要知道插件放在哪

#### 方案 C：子目录 + 启动辅助（混合方案）

**原理**：插件二进制放在 `bin/plugins/{name}/` 子目录，通过启动辅助桥接 DLL 搜索。

**L3 进程轨**：
1. 发布包：`plugins/codelabs/skill_codelabs.exe` + 一个 tiny launcher（或直接 CordisHostManager 启动时设置 PATH）
2. CordisHostManager 启动插件进程时，将 `PATH` 设为：`宿主bin;宿主bin/plugins/codelabs;原PATH`

**优点**：目录隔离，不会污染宿主 bin/。

**缺点**：需要 CordisHostManager 修改启动进程的环境变量设置。

#### 方案 D：独有依赖识别 + 安装期复制（辅助方案，与 A/B/C 可叠加）

**原理**：对于插件独有的依赖（宿主 bin/ 中没有的），在安装插件时识别并复制到宿主 bin/。

**实现**：
1. plugingen 生成的 plugin.yaml 新增 `uniqueDeps` 字段：`["my_plugin_sdk", "special_util"]`
2. CordisHostManager 在启动插件前，检查 `uniqueDeps` 中的包是否在宿主 bin/ 已有对应 DLL
3. 没有则到开发环境的 libs/ 对应目录找 DLL → 复制到运行时 bin/
4. pluginuninstall 对称清理

**独有依赖识别手段**：
- **声明式**（推荐）：插件作者在 plugin.yaml 里显式列出独有依赖
- **自动式**：post-build 脚本对比 cjpm.toml 依赖列表与宿主已安装 DLL 列表（通过 `runtime/bin/*.dll`），差集即为独有依赖

### 6.3 推荐组合：主方案 A + 辅助方案 D

| 维度 | 决策 | 理由 |
|------|------|------|
| L3 进程轨 DLL 搜索 | **方案 A**（SetDllDirectory + PATH 设置） | 对现有 CordisHostManager 改动最小 |
| L2 动态库轨 DLL 搜索 | **方案 A**（宿主启动时 SetDllDirectory 一次） | 一次配置终身受益 |
| 独有依赖处理 | **方案 D**（plugin.yaml 声明 + 安装期复制） | 显式声明最可靠，自动识别作为增强 |
| 发布包裁剪 | **改造 package_release** | 只收集插件二进制，跳过依赖 DLL |
| 文件链接 | **暂不实现**，方案 D 复制即可 | 硬链接/符号链接在 Windows 上需要管理员权限且跨卷不支持；文件系统不成为轻量化瓶颈（依赖 DLL 总量约 30MB） |

### 6.4 关键实施点

#### 实施点 1：运行时 DLL 搜索路径配置

**CordisHostManager**（L3 轨）增强：
```
在 reconcile → launchPlugin → Process.spawn 之前：
  1. 获取宿主安装目录（从 agentskills-runtime.exe 所在路径推导）
  2. 设 PATH = `${hostBin};${pluginDir};${原PATH}`
  3. spawn 子进程
```

**PluginDylibLoader**（L2 轨）增强：
```
在 PluginDylibLoader 初始化时（宿主启动阶段）：
  1. 调 SetDllDirectory(hostBinPath) 注册宿主 bin 为搜索目录
  2. 之后每次 PackageInfo.load 自动受益
```

#### 实施点 2：发布包裁剪

**package_release** 脚本增强：
```
当前：打包整个 target/ 目录
改为：
  1. 识别 mode（sync → L2 动态库，process → L3 可执行）
  2. L2 轨：只复制 libskill_{name}.dll（或 .so/.dylib）
  3. L3 轨：只复制 skill_{name}.exe（或对应平台格式）
  4. 添加 lightweight-manifest.json：
     {
       "runtimeDeps": ["f_orm", "f_data", "f_base", ...],  // 运行时依赖列表
       "uniqueDeps": []                                    // 独有依赖（若有）
     }
```

#### 实施点 3：独有依赖安装/卸载

**CordisHostManager.launchPlugin** 增强：
```
launchPlugin(plugin):
  1. 读 plugin.yaml 的 uniqueDeps 字段（若有）
  2. 对每个 uniqueDep：
     a. 查 runtime/bin/ 是否已存在 lib{uniqueDep}.dll
     b. 不存在 → 尝试从开发环境 libs/{uniqueDep}/ 找 .dll → 复制到 runtime/bin/
     c. 不存在且找不到 → 报错："缺少独有依赖 {uniqueDep}"
  3. 执行原有启动流程
```

**pluginuninstall** 增强：
```
uninstall(pluginName):
  1. 执行原有三层卸载（运行时层 + 静态资产层 + 数据库痕迹层）
  2. 新增：读 lightweight-manifest.json 的 uniqueDeps
  3. 对每个 uniqueDep：
     a. 查 runtime/bin/lib{uniqueDep}.dll
     b. 存在且仅被此插件使用 → 删除
     c. 被多个插件使用 → 保留
  4. 输出清理报告
```

#### 实施点 4：plugingen 脚手架增强

plugingen 生成的 plugin.yaml 新增字段：
```yaml
name: my_plugin
mode: process
# ... 现有字段 ...

# 新增：独有依赖声明（宿主 libs/ 中没有的依赖）
uniqueDeps:
  - my_special_sdk
  - custom_util
```

plugingen 新增 post-build hooks：
```
post-build:
  1. 扫描 cjpm.toml [dependencies]
  2. 对比宿主 runtime/bin/*.dll（若开发环境有 PC 客户端）
  3. 输出 diff 报告：哪些依赖在运行时已有、哪些是独有
  4. 自动填充 plugin.yaml 的 uniqueDeps 字段（若开发者未显式声明）
```

### 6.5 编译流程不变的保证

**轻量化不改变编译流程**——开发者依然：
1. `plugingen --name my_plugin --mode process` 生成脚手架 → 自动生成完整 cjpm.toml（含全部依赖声明）
2. 在 `skills/my_plugin/scripts/cj/` 写插件代码
3. 在技能目录下执行 `cjpm build` → 完整编译（所有依赖参与链接）
4. 发布时用增强的 package_release 打包 → 自动裁剪为极简发布包

**编译期全依赖 vs 发布期极简裁剪** 的分离是本方案的核心设计原则。

---

## 七、Windows DLL 搜索路径 Spike 验证计划

### 7.1 Spike-1：SetDllDirectory 在子进程中的行为验证

**目标**：验证通过 PATH 设置 + SetDllDirectory 是否能让 L3 进程插件找到宿主 bin/ 下的依赖 DLL。

**步骤**：
1. 在 CordisHostManager.launchPlugin 中，spawn 子进程前设置 PATH 环境变量
2. 启动一个最简 L3 插件（只依赖 jsonvalue，宿主 bin/ 中有 libjsonvalue.dll）
3. 验证插件是否能正常启动、jsonvalue 是否能被正确加载

**预期结果**：✅ 插件正常启动，依赖 DLL 从宿主 bin/ 加载成功。

**风险缓解**：如果 PATH 设置在子进程中不生效 → 改用 `CreateProcess` 的 `lpEnvironment` 参数显式传递环境变量。

### 7.2 Spike-2：L2 动态库轨的 PackageInfo.load 依赖加载

**目标**：验证宿主进程 SetDllDirectory 后，PackageInfo.load 加载插件动态库时是否能正确解析它的内部依赖。

**步骤**：
1. 宿主启动时调用 `SetDllDirectory(hostBinPath)`
2. 用 PackageInfo.load 加载一个 L2 插件（依赖 fountain/f_orm 等）
3. 验证 f_orm DLL 从宿主 bin/ 加载成功

**预期结果**：✅ 插件加载成功。

### 7.3 Spike-3：发布包裁剪后插件离线运行验证

**目标**：验证极简发布包（只有插件二进制，无依赖 DLL）在离线安装后能否正常运行。

**步骤**：
1. 在开发环境编译 codelabs 插件 → package_release 裁剪 → 得到极简发布包
2. 在一个全新的 PC 客户端安装目录中，手动放置极简发布包
3. 启动 runtime → 验证插件能否被 CordisHostManager 正常拉起

**预期结果**：✅ 插件正常运行，所有依赖从宿主 bin/ 加载。

---

## 八、关键设计决策与风险

### 决策表

| 编号 | 决策点 | 决策 | 原因 |
|------|--------|------|------|
| D-01 | 轻量化主方案 | 方案 A（DLL 搜索路径增强）+ 方案 D（独有依赖复制） | 实现成本最低、改动最小、与现有架构兼容 |
| D-02 | 文件链接 vs 文件复制 | **优先文件复制** | 硬链接需要管理员权限、跨卷不支持；符号链接同样需要特权 |
| D-03 | 发布包裁剪时机 | **package_release 打包时裁剪** | 不在 cjpm build 时处理，保持编译流程纯净 |
| D-04 | 独有依赖声明方式 | **plugin.yaml 声明 + post-build 自动填充** | 显式声明优先，自动识别作为辅助 |
| D-05 | L1 内嵌轨是否参与 | **不参与轻量化** | L1 与宿主编译期绑定，天然依赖宿主所有库 |
| D-06 | 宿主 bin/ 路径获取 | **从可执行文件所在目录推导** | `Path.dirname(args[0])` 或 `std.env.executablePath()` |
| D-07 | 卸载时独有依赖清理 | **清理引用计数为零的 DLL** | 防止 A 插件和 B 插件都装过的独有依赖被互相误删 |
| D-08 | SetDllDirectory 安全风险 | **编译期配置 trusted directories** | 或在宿主启动时显式调用 `SetDllDirectoryW(L"")` 禁用当前目录搜索 |

### 风险表

| 编号 | 风险 | 等级 | 缓解措施 |
|------|------|------|---------|
| R-01 | `SetDllDirectory` 禁用安全搜索模式 → DLL 劫持 | 中 | 只添加宿主 bin 这一个可信目录；插件目录不在搜索路径中 |
| R-02 | PATH 设置在 CordisHostManager.spawn 后未正确传递 | 中 | Spike-1 先验证；若失败改用 `CreateProcess` 显式 `lpEnvironment` |
| R-03 | 插件升级时宿主已有的独有依赖版本冲突 | 低 | cjpm.toml 依赖版本锁定；安装时检查版本匹配 |
| R-04 | Windows vs Linux vs macOS DLL/SO/DYLIB 搜索路径差异 | 中 | 三平台分别验证；L3 进程轨的 PATH 设置跨平台通用 |
| R-05 | 仓颉编译期全依赖 vs 发布期无依赖导致"编译通过但运行缺 DLL" | 中 | package_release 打包后立即做启动验证（Spike-3 自动化） |
| R-06 | pluginuninstall 误删被其他插件共享的独有依赖 DLL | 低 | 实现"引用计数"机制：安装时 `plugin-unique-deps.json` 记录哪些插件用了哪些独有依赖 |
| R-07 | `SetDllDirectory` 被宿主其他模块（如 fountain 初始化）抢先调用 | 低 | CordisHostManager 在 reconcile 时才设置，在 fountain 初始化之后 |

---

## 九、后续步骤指引

### 9.1 Spike 先行（验证后再写 spec）

**研究结论里有三个 Spike 必须先验证**，验证结果决定 spec 的具体形态：

1. **Spike-1**：SetDllDirectory + PATH 设置是否能让 L3 插件进程找到宿主依赖 DLL
2. **Spike-2**：宿主进程 SetDllDirectory 后 PackageInfo.load 的依赖解析是否正确
3. **Spike-3**：极简发布包（只有 exe/dll）在全新环境中能否正常运行

**如果三个 Spike 全部通过** → 直接进 spec 步。
**如果任一 Spike 失败** → 回到方案 B（插件二进制放入宿主 bin/）作为 fallback。

### 9.2 spec 步要固化的需求项（REQ-LW 系列）

| 需求 ID | 需求标题 | 来源 |
|---------|---------|------|
| REQ-LW-001 | CordisHostManager 启动插件时设置 DLL 搜索路径（PATH + SetDllDirectory） | D-01 |
| REQ-LW-002 | PluginDylibLoader 宿主启动时设置 DLL 搜索目录 | D-01 |
| REQ-LW-003 | package_release 发布包轻量化裁剪：只收集插件二进制 | D-03 |
| REQ-LW-004 | plugin.yaml 新增 uniqueDeps 独有依赖声明字段 | D-04 |
| REQ-LW-005 | 独有依赖安装期自动处理（复制宿主 bin/） | D-01 |
| REQ-LW-006 | pluginuninstall 对称清理独有依赖（带引用计数） | D-07 |
| REQ-LW-007 | plugingen post-build 自动识别独有依赖并填充 plugin.yaml | D-04 |
| REQ-LW-008 | 极简发布包离线安装后启动验证自动化 | R-05 缓解 |

### 9.3 design 步要细化的结构

1. **CordisHostManager 启动流程增强**：在 reconcile → launchPlugin → Process.spawn 之间插入 DLL 搜索路径设置 + 独有依赖处理
2. **PluginDylibLoader 初始化增强**：宿主启动时一次性 SetDllDirectory
3. **package_release 改造**：新增 lightweight 模式，识别 mode 裁剪产物
4. **plugin.yaml schema 扩展**：uniqueDeps 字段定义
5. **plugin-unique-deps.json 引用计数机制**：安装/卸载时读写
6. **跨平台适配**：Windows DLL vs Linux SO vs macOS DYLIB 搜索差异

### 9.4 任务规划（大致分类）

| 任务分类 | 典型任务 | 依赖 |
|---------|---------|------|
| Spike 验证 | Spike-1/2/3 三个验证任务 | 无（先行） |
| 宿主侧增强 | CordisHostManager DLL 搜索路径 + PluginDylibLoader 增强 | Spike 通过 |
| 工具链增强 | plugingen post-build + package_release 裁剪 | Spike 通过 |
| 卸载工具增强 | pluginuninstall 独有依赖清理 | package_release 完成 |
| 集成验证 | 极简发布包端到端验证 | 以上全部 |
| 文档更新 | plugin-system spec/design 追加 v3.4 轻量化章节 | 全部完成 |

---

# 附录 A：关键文件索引

| 用途 | 文件 | 备注 |
|------|------|------|
| 插件系统主干 spec | `.codeartsdoer/specs/plugin-system/spec.md` v3.3 | 轻量化的前置依据 |
| 插件系统主干 design | `.codeartsdoer/specs/plugin-system/design.md` | 架构参考 |
| entity 插件 L2 示例 | `skills/entity/cjpm.toml` + `plugin.yaml` | L2 依赖膨胀案例 |
| codelabs 插件 L3 示例 | `skills/codelabs/cjpm.toml` + `plugin.yaml` | L3 最小依赖案例 |
| plugin-spi 包 | `libs/plugin-spi/` | 插件稳定契约层 |
| CordisHostManager | `src/plugin/cordis_host_manager.cj` | L3 轨宿主集成 |
| PluginDylibLoader | `src/plugin/plugin_dylib_loader.cj` | L2 轨动态库加载 |
| plugingen 工具 | `src/plugin/tools/plugingen/` | 确定性代码生成 |
| pluginuninstall 工具 | `src/plugin/tools/pluginuninstall/` | 对称卸载 |
| PC 客户端运行时 DLL | `D:\users\patrick\AppData\Roaming\agentskills-runtime-pc\runtime\win-x64\release\bin\` | 运行时依赖全集 |
| fountain 开发源码 | `libs/fountain/` | 开发期依赖源码 |
| Windows DLL 搜索顺序 | https://learn.microsoft.com/en-us/windows/win32/dlls/dynamic-link-library-search-order | SetDllDirectory 文档 |

---

# 附录 B：仓颉编译与运行时依赖的分离可行性

## B.1 `cjpm build` 的编译期依赖解析

仓颉 cjpm 在编译时**严格解析所有 cjpm.toml 中声明的依赖**——编译器需要这些依赖的源码/中间产物来做类型检查、链接、符号解析。缺少任何依赖都会导致编译失败。

**这意味着**：我们无法让插件在编译期"只声明 plugin-spi 这一个依赖"，然后运行时再通过某种机制动态加载 fountain 等库——编译期类型检查通不过。

## B.2 运行时 `--dy-std` 的动态链接行为

`--dy-std` 让动态库/可执行文件使用**动态链接的标准库**而非静态链接。在 Windows 上，这意味着 DLL/EXE 内部有导入表（Import Table），列出它需要的所有 DLL。OS 加载器按 DLL 搜索顺序逐个定位这些 DLL。

**轻量化的核心就是**：让所有依赖 DLL 的运行时位置（宿主 bin/）在 OS 搜索顺序里被命中。

## B.3 为什么不做"编译期依赖裁剪"

理论上可以：让插件的 cjpm.toml 只声明 plugin-spi + cordis_plugin，fountain 和 magic 的依赖通过某种"运行时反射调用"来使用。

**实际上不可能**：
- 仓颉是静态类型语言，编译期必须知道所有 import 的类型
- 插件代码 `import f_orm.xxx` 必须有 f_orm 的类型定义才能编译
- 不能改成 `import runtime_reflection` 然后运行时再解析——那等于重写整个插件 API

**结论**：编译期全依赖是仓颉语言的硬约束，轻量化的正确方向是**运行时路径桥接**，而不是**编译期依赖裁剪**。

---

# 附录 C：Windows 硬链接 / 符号链接评估

## C.1 硬链接（Hard Link）

- 同一文件系统卷内，一个文件有多个目录项
- 创建需要管理员权限（`fsutil hardlink create`）
- 插件独有的 DLL 如果在 `skills/{name}/` 下创建硬链接指向 `runtime/bin/` 下的 DLL，理论上可以省复制
- **问题**：跨卷不支持；权限门槛高；卸载时如何判断是否是硬链接（避免删除被宿主和多个插件共享的 DLL）

## C.2 符号链接（Symbolic Link）

- 可以跨卷
- 创建需要管理员权限 + 开发者模式（Developer Mode）
- 普通用户环境通常无法创建符号链接
- 同样的引用计数问题

## C.3 结论

**轻量化瓶颈不在文件复制**：DLL 总量约 30MB（所有 fountain 子包 + plugin-spi + json4cj 等），一个插件独有的 DLL 通常只有几 KB ~ 几 MB。复制的成本远低于硬链接/符号链接的复杂度和权限问题。

**推荐**：先用复制方案上线，后续若发现大量独有依赖导致空间浪费，再评估链接机制。

---

# 附录 D：跨平台差异速查表

| 维度 | Windows | Linux | macOS |
|------|---------|-------|-------|
| 动态库扩展名 | `.dll` | `.so` | `.dylib` |
| DLL 搜索顺序 | 可执行文件目录 → 系统目录 → PATH | `LD_LIBRARY_PATH` → 可执行文件 rpath | `DYLD_LIBRARY_PATH` → `@executable_path` |
| 运行时设置搜索路径 | `SetDllDirectory()` | 无对应 API（只能设环境变量或 rpath） | `dlopen` 时用 `RTLD` flag |
| `--dy-std` | ✅ 必需 | ✅ 必需 | ✅ 必需 |
| PATH 设置生效 | ✅ 子进程继承 | ✅ 子进程继承 | ✅ 子进程继承 |

**关键洞察**：L3 进程轨通过设置 PATH 环境变量来桥接 DLL 搜索路径——PATH 是跨平台通用的，三个平台都支持。`SetDllDirectory` 只是 Windows 上的增强，Linux/macOS 有各自的机制（`LD_LIBRARY_PATH`、`DYLD_LIBRARY_PATH`）。

---

## 研究完成判定

研究文档到此结束。核心结论：

1. **轻量化完全可行**，核心路径是"运行时 DLL 搜索路径桥接"（方案 A），辅助"独有依赖安装期复制"（方案 D）。
2. **三个 Spike 必须先做**——SetDllDirectory/PATH 在 L3/L2 两轨上的行为验证 + 极简发布包端到端验证。
3. **编译流程完全不变**——开发者继续用 plugingen 生成完整依赖的脚手架，继续在技能目录下 cjpm build。轻量化发生在发布包裁剪和安装期路径配置两个环节。
4. **独有依赖通过 plugin.yaml 显式声明 + 安装期复制处理**，带引用计数防误删。
5. **不涉及仓颉 cjpm 编译器改造**，全部在宿主 runtime 侧和工具链侧实现。

---

**下一步**：三个 Spike 验证 → spec 步固化 REQ-LW-001 ~ REQ-LW-008。
