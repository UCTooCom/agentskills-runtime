# design.md —— 插件轻量化方案技术设计

> **工程 ID**: plugin-lightweight
> **阶段**: design（SDD step 3）
> **版本**: v1.0
> **创建日期**: 2026-11-03
> **状态**: Draft — 待 gate-design 闸口确认
> **前置文档**: [research.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/research.md)（已确认）、[spec.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/spec.md)（已确认）、[SPIKE-1-RESULT.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/spike-1/SPIKE-1-RESULT.md)

---

# 1. 设计概述

## 1.1 设计目标

1. **编译流程零侵入**：开发者继续用 plugingen 脚手架 → cjpm build，插件目录内完整依赖声明不变
2. **发布包真·极简**：只有 `{name}.exe`（L3）或 `lib{name}.dll`（L2），零依赖 DLL
3. **运行时自动桥接**：宿主启动时设置 DLL 搜索路径，插件运行时从宿主 bin/ 加载依赖
4. **独有依赖自管理**：插件独有的依赖 DLL，安装时自动复制，卸载时带引用计数清理
5. **跨平台可适配**：Windows (PATH + SetDllDirectory) / Linux (LD_LIBRARY_PATH) / macOS (DYLD_LIBRARY_PATH)

## 1.2 设计原则

| 编号 | 原则 | 说明 |
|------|------|------|
| P-01 | **改动最小化** | 只增量修改 CordisHostManager / PluginDylibLoader / plugingen / pluginuninstall / package_release 五个模块，不改动 cjpm 编译器和现有插件三轨架构 |
| P-02 | **宿主侧优先** | 所有 DLL 搜索路径配置在宿主侧完成，插件二进制本身无感知 |
| P-03 | **声明优先于自动** | uniqueDeps 允许开发者显式声明，打包期自动识别作为兜底（fail-safe） |
| P-04 | **引用计数防误删** | 多个插件共享独有依赖时，卸载单个插件不误删 |
| P-05 | **向后兼容** | 旧版携带完整依赖 DLL 的发布包继续能加载；SetDllDirectory 不破坏原有 DLL 搜索路径 |
| P-06 | **失败安全** | PATH 设置失败 / SetDllDirectory 返回 false / 独有依赖复制失败 → 终止启动并给清晰错误 |

## 1.3 技术选型

| 组件 | 技术选型 | 说明 |
|------|---------|------|
| 宿主侧增强 | 仓颉（修改现有代码） | CordisHostManager / PluginDylibLoader 仓内增量修改 |
| PATH 传递 | `ystyle::cordis_core.PluginEntry` + 宿主 wrapper | CordisHostManager 在 `toCordisEntry` 时设置 `env["PATH"]` |
| SetDllDirectory | Windows `kernel32.dll` FFI | PluginDylibLoader 初始化阶段调 FFI |
| SetDllDirectory（跨平台） | 各平台对应 API 抽象 | Linux 设 `LD_LIBRARY_PATH`、macOS 设 `DYLD_LIBRARY_PATH` |
| plugin.yaml 解析 | 现有 yaml4cj | 新增 uniqueDeps 字段（Option<List<String>>） |
| 引用计数存储 | JSON 文件（plugin-unique-deps.json） | 宿主 bin/ 同级目录，与 PC 客户端安装清单同目录 |
| package_release | 仓颉脚本（`src/scripts/package_release/main.cj`） | 现有打包脚本内增规则 1.5 + 独有依赖随包 + 打包后校验 |
| plugingen 模板 | 仓颉（`PluginGenerator.cj` / `CrudPluginGenerator.cj`） | 脚手架 plugin.yaml 写入 `uniqueDeps: []` 占位 |

---

# 2. 系统架构

## 2.1 整体架构图

```
┌─────────────────────────────────────────────────────────────────────┐
│                        极简发布包（只有二进制）                        │
│  ┌──────────────┐  ┌───────────────┐  ┌──────────────────────────┐  │
│  │ skill_a.exe  │  │ light-manifest │  │ plugin.yaml               │  │
│  └──────────────┘  └───────json────┘  └──────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
                              ▼ install
┌─────────────────────────────────────────────────────────────────────┐
│                     PC 客户端安装目录                                 │
│  ┌────────────────────────────────────────────────────┐             │
│  │  runtime/{platform}/release/bin/                   │             │
│  │  ├── agentskills-runtime.exe                        │             │
│  │  ├── libcangjie-runtime.dll      ──┐                │             │
│  │  ├── libf_*.dll (40+)            │ 宿主自带         │             │
│  │  ├── libplugin_spi.dll           │                │             │
│  │  ├── libjson4cj.dll              │                │             │
│  │  ├── ... (280+ DLL)              ┘                │             │
│  │  ├── my_plugin_sdk.dll  ← 独有依赖复制进来的        │             │
│  │  └── special_util.dll   ← 独有依赖复制进来的        │             │
│  ├────────────────────────────────────────────────────┤             │
│  │  runtime/{platform}/release/bin/../                │             │
│  │  ├── plugin-unique-deps.json  ← 引用计数           │             │
│  │  └── pc-install-manifest.json ← 宿主自身清单（保护）│             │
│  ├────────────────────────────────────────────────────┤             │
│  │  runtime/{platform}/release/bin/skills/{name}/     │             │
│  │  └── skill_a.exe  ← 插件二进制                     │             │
│  └────────────────────────────────────────────────────┘             │
└─────────────────────────────────────────────────────────────────────┘
                              ▼ runtime startup
┌─────────────────────────────────────────────────────────────────────┐
│                        宿主运行时                                     │
│  ┌──────────────────┐  PATH + 独有依赖处理  ┌─────────────────────┐ │
│  │ CordisHostManager │ ──────────────────▶  │ 子进程 skill_a.exe  │ │
│  │ (L3 轨管理)        │   DLL 搜索顺序命中   │                    │ │
│  │                   │   宿主 bin/ 的 DLL    │ OS: load DLL ──▶  │ │
│  └──────────────────┘                       └─────────────────────┘ │
│                                                                     │
│  ┌──────────────────┐  SetDllDirectory     ┌─────────────────────┐ │
│  │ PluginDylibLoader │ ──────────────────▶  │ PackageInfo.load()  │ │
│  │ (宿主启动时设一次) │   注册搜索目录        │ (L2 轨动态库加载)   │ │
│  └──────────────────┘                       └─────────────────────┘ │
└─────────────────────────────────────────────────────────────────────┘
```

## 2.2 模块划分

| 模块 | 所属 | 改动类型 | 对应 REQ |
|------|------|---------|---------|
| CordisHostManager（增强） | `src/plugin/cordis_host_manager.cj` | 修改（+ 新增方法） | REQ-LW-001, REQ-LW-005 |
| PluginDylibLoader（增强） | `src/plugin/plugin_dylib_loader.cj` | 修改（+ 新增方法） | REQ-LW-002 |
| PluginManifestEntry（schema 扩展） | `src/plugin/` 下的 manifest 解析类 | 修改（+ uniqueDeps 字段） | REQ-LW-004 |
| LightweightDepHelper（新） | `src/plugin/lightweight_dep_helper.cj` | **新建**（宿主 bin 路径推导 + 独有依赖管理 + 引用计数） | REQ-LW-005, REQ-LW-006 |
| plugingen（模板增强） | `src/plugin/tools/plugingen/` | 修改（plugin.yaml 模板写入 `uniqueDeps: []`） | REQ-LW-007 |
| pluginuninstall（增强） | `src/plugin/tools/pluginuninstall/pluginuninstall.cj` | 修改（+ 第四层清理） | REQ-LW-006 |
| package_release（增强） | `src/scripts/package_release/main.cj` | 修改（规则 1.5 + 独有依赖随包 + 打包后校验） | REQ-LW-003, REQ-LW-007, REQ-LW-008 |

## 2.3 组件交互总览

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "宿主启动" as BOOT
participant "PluginDylibLoader" as PDL
participant "SetDllDirectory\n(Windows)" as API

BOOT -> PDL: initialize()
PDL -> PDL: LightweightDepHelper.getHostBinPath()
PDL -> API: SetDllDirectoryW(hostBinPath)

== 后续 L3 插件启动 ==
participant "CordisHostManager" as CHM
participant "PluginManifestEntry" as PMA
participant "LightweightDepHelper" as HELPER
participant "cordis PluginEntry" as CORE
participant "OS" as OS

CHM -> PMA: 读 uniqueDeps
CHM -> HELPER: ensureUniqueDepsReady(entry.uniqueDeps)
HELPER -> HELPER: 复制缺失独有依赖 DLL 到宿主 bin/
HELPER -> HELPER: 更新 plugin-unique-deps.json

CHM -> CHM: toCordisEntry(entry)
CHM -> HELPER: buildChildProcessPath()
HELPER -> HELPER: PATH = hostBin + ";" + 原PATH
CHM -> CORE: env["PATH"] = newPath
CHM -> OS: launch(childProcess)
OS -> OS: DLL 搜索顺序命中宿主 bin/
@enduml
```

---

# 3. 详细设计

## 3.1 LightweightDepHelper（新建，宿主侧核心助手类）

### 3.1.1 职责

1. 宿主 bin 路径推导（跨平台）
2. 独有依赖就绪检查与复制
3. 引用计数文件读写
4. PATH 构建

### 3.1.2 类设计

```
LightweightDepHelper
├── hostBinPath: String          // 宿主 bin/ 绝对路径（首次调用后缓存）
├── platform: Platform           // 当前平台（Windows/Linux/macOS）
│
├── getHostBinPath(): String    // 从 agentskills-runtime.exe 推导
├── getHostBinPathOrPanic(): String // 推导失败抛 LwConfigException
│
├── buildChildProcessPath(origPath: String): String
│                                // PATH = hostBin + ";" + origPath
│
├── setDllSearchDir(hostBinPath: String): Bool
│                                // Windows: SetDllDirectoryW / Linux: LD_LIBRARY_PATH / macOS: DYLD_LIBRARY_PATH
│
├── ensureUniqueDepsReady(deps: List<String>): DepResult
│                                // 逐个检查并复制缺失的独有依赖 DLL
│
├── loadRefCount(): RefCountFile
├── saveRefCount(file: RefCountFile): Unit
├── incRefCount(depName: String, pluginName: String): Unit
├── decRefCount(depName: String, pluginName: String): Bool
│                                // 返回是否归零
│
├── isDepInHostManifest(depName: String): Bool
│                                // 检查宿主安装清单中是否已有此 DLL
│
└── resolveDepDllName(depName: String): String
                                 // "my_sdk" → "libmy_sdk.dll" (Windows) / "libmy_sdk.so" (Linux)
```

### 3.1.3 宿主 bin 路径推导逻辑

```
伪代码 getHostBinPath():
  exeDir = Path.dirname(std.env.executablePath())
  // 宿主可执行文件路径形如:
  //   D:\users\patrick\...\runtime\win-x64\release\bin\agentskills-runtime.exe
  // 或 runtime/linux-x64/release/bin/agentskills-runtime
  // 所以 exeDir 本身就是 hostBinPath！
  hostBinPath = exeDir
  if (!Directory.exists(hostBinPath)):
    throw LwConfigException("宿主 bin 目录不存在: ${hostBinPath}")
  return hostBinPath
```

**推导依据**：PC 客户端安装后，所有运行时 DLL 和宿主 exe 都直接平铺在 `runtime/{platform}/release/bin/` 目录下（见 research.md §2.1）。exe 所在目录就是 hostBinPath。

### 3.1.4 独有依赖复制逻辑

```
伪代码 ensureUniqueDepsReady(deps):
  hostBin = getHostBinPathOrPanic()
  refFile = loadRefCount()        // 从 hostBin/../plugin-unique-deps.json 读

  for each depName in deps:
    dllName = resolveDepDllName(depName)   // "my_sdk" → "libmy_sdk.dll"
    targetPath = Path.combine(hostBin, dllName)

    if File.exists(targetPath):
      // 已有 → 跳过复制，只更新引用计数
      incRefCount(depName, pluginName)
      continue

    // 缺失 → 尝试从开发环境 libs/ 找
    sourceCandidates = [
      "${workspaceRoot}/libs/${depName}/target/release/bin/${dllName}",
      "${workspaceRoot}/libs/${depName}/target/release/${dllName}",
    ]
    // + 从当前 skills/{name}/ 的 cjpm.toml path 声明推导
    sourcePath = sourceCandidates.find(File.exists)

    if (sourcePath == null):
      throw LwDepMissingException(
        "独有依赖 DLL 不存在: ${depName} (期望在宿主 bin/ 或开发环境 libs/)")

    File.copy(sourcePath, targetPath, overwrite: false)
    incRefCount(depName, pluginName)

  saveRefCount(refFile)
```

### 3.1.5 引用计数文件路径

```
plugin-unique-deps.json 的位置:
  宿主 bin/ 同级目录，即:
    {hostBin}/../plugin-unique-deps.json
  完整路径示例:
    D:\users\patrick\...\runtime\win-x64\release\plugin-unique-deps.json
```

**为什么同级**：与 PC 客户端安装目录中的 `.pc-integrity.json`、`pc-install-manifest.json` 等元数据文件并列，宿主 bin/ 目录本身不混入 JSON。

### 3.1.6 宿主自身 DLL 保护判断

```
伪代码 isDepInHostManifest(depName):
  // {hostBin}/../pc-install-manifest.json 是宿主原始安装清单
  // 其中列出了宿主自带的所有 DLL 名
  manifest = loadJson("{hostBin}/../pc-install-manifest.json")
  dllName = resolveDepDllName(depName)
  return manifest.bundledDlls.contains(dllName)
```

---

## 3.2 CordisHostManager 增强（REQ-LW-001, REQ-LW-005）

### 3.2.1 改动位置

文件：`src/plugin/cordis_host_manager.cj`（现有 516 行）

**改动 1**：新增 `loadLightweightBridge()` 方法

在 `init()` 构造函数中调用一次，缓存 hostBinPath。

```cj
// 新增 import
import magic.plugin.LightweightDepHelper

// 新增字段
private let lwHelper: LightweightDepHelper

// 增强 init()
public init() {
    // ... 原有代码不变 ...
    this.lwHelper = LightweightDepHelper()
}

// 新增方法：在 loadProcessPlugins 入口处桥接轻量依赖
private func prepareLightweightFor(entry: PluginManifestEntry): Bool {
    // 1. 独有依赖就绪
    match (entry.uniqueDeps) {
        case Some(deps) =>
            try {
                this.lwHelper.ensureUniqueDepsReady(deps)
            } catch (e: Exception) {
                LogUtils.error("[CordisHostManager] lightweight: 独有依赖处理失败 '${entry.name}': ${e.message}")
                return false
            }
        case None => ()
    }
    return true
}
```

**改动 2**：增强 `toCordisEntry()` 方法

在构造 cordis PluginEntry 后，为子进程设置 PATH 环境变量。

```cj
// 现有方法（增强）
private func toCordisEntry(entry: PluginManifestEntry): PluginEntry {
    // ... 原有 toCordisEntry 逻辑不变 ...
    let cordisEntry = PluginEntry(entry.name, cmd)
    cordisEntry.args = entry.args

    // ★ 新增：为子进程设置 PATH（让 OS DLL 搜索顺序命中宿主 bin/）
    let origPath = match (std.env.getVariable("PATH")) {
        case Some(v) => v
        case None => ""
    }
    let newPath = this.lwHelper.buildChildProcessPath(origPath)
    cordisEntry.setEnv("PATH", newPath)

    return cordisEntry
}
```

**改动 3**：增强 `loadProcessPlugins()` 方法

在 for 循环中，为每个 process 插件先调 `prepareLightweightFor()`。

```cj
// 现有方法（增强，在 for 循环内插入调用）
for (entry in list.plugins) {
    // ... 原有 mode / enabled / skip 检查不变 ...

    // ★ 新增：轻量依赖桥接（独有依赖处理）
    if (!this.prepareLightweightFor(entry)) {
        result.failed.add("${entry.name}(lightweight deps not ready)")
        continue
    }

    // ... 后续 toCordisEntry / addDesired / reconcileDesired 不变 ...
}
```

### 3.2.2 不需要改动的地方

- `resolvePluginCommand()` —— 路径解析逻辑不变（command 还是宿主工作目录相对）
- `activateProcessPlugin()` / `deactivateProcessPlugin()` —— 增删的插件也走 reconcileDesired，自动受益 PATH 设置
- `shutdownAll()` —— 不变
- `inspectProcessPlugin()` —— 不变

---

## 3.3 PluginDylibLoader 增强（REQ-LW-002）

### 3.3.1 改动位置

文件：`src/plugin/plugin_dylib_loader.cj`（现有 152 行）

### 3.3.2 改动方案

**改动 1**：新增 `initializeDllSearch()` 方法

宿主启动流程中，PluginHostManager 构造 PluginDylibLoader 后，**立即**调一次。

```cj
// 新增 import
import magic.plugin.LightweightDepHelper
import magic.log.LogUtils

// 增强类
public class PluginDylibLoader {
    private let registry: PluginRegistry
    private let lwHelper: LightweightDepHelper

    public init(registry: PluginRegistry) {
        this.registry = registry
        this.lwHelper = LightweightDepHelper()
    }

    // ★ 新增：宿主启动时一次性调用
    // 在宿主 app.run() / PluginHostManager.init() 中调一次
    public func initializeDllSearch(): Unit {
        let hostBinPath = this.lwHelper.getHostBinPathOrPanic()
        let ok = this.lwHelper.setDllSearchDir(hostBinPath)
        if (!ok) {
            LogUtils.warn("[PluginDylibLoader] SetDllDirectory 返回 false，L2 动态库可能加载失败")
        } else {
            LogUtils.info("[PluginDylibLoader] DLL 搜索目录已设置: ${hostBinPath}")
        }
    }
}
```

**改动 2**：`loadFromDylib()` 中的异常处理增强

如果 PackageInfo.load 因 DLL 搜索失败抛异常，日志里加上 hostBinPath 诊断信息。

```cj
// 现有 catch 块（增强）
try {
    PackageInfo.load(libPathWithoutExt)
} catch (e: Exception) {
    // ★ 新增诊断信息：检查 DLL 搜索目录是否配置
    LogUtils.error("[PluginDylibLoader] failed to load dylib '${libPath}': ${e.message}")
    LogUtils.error("[PluginDylibLoader] 诊断: 宿主 DLL 搜索目录已设置 = ${this.lwHelper.dllSearchDirSet}")
    // ... 原有 Err 返回不变 ...
}
```

### 3.3.3 初始化时机

`initializeDllSearch()` 必须在 **宿主启动早期**、**首次 PackageInfo.load() 之前** 调用。

宿主 `main()` / `app.run()` 推荐顺序：
```
main():
  1. fountain App.run()          ← fountain 自身初始化（含 BeanFactory）
  2. PluginHostManager.init()    ← 内部创建 PluginDylibLoader
  3. PluginDylibLoader.initializeDllSearch()  ← ★ SetDllDirectory 一次
  4. PluginDylibLoader.loadFromDylib(...)     ← 后续 L2 动态库加载自动受益
```

---

## 3.4 PluginManifestEntry schema 扩展（REQ-LW-004）

### 3.4.1 改动位置

plugin.yaml 的解析类（在 `src/plugin/` 下，具体文件由 search 确定）

### 3.4.2 新增字段

```cj
// 现有 PluginManifestEntry 类（增强）
public class PluginManifestEntry {
    // ... 现有字段不变 ...
    public var uniqueDeps: ?ArrayList<String> = None    // ★ 新增：独有依赖声明（可选）
}
```

### 3.4.3 plugin.yaml 解析增强

yaml4cj 解析时，`uniqueDeps` 字段映射到 `uniqueDeps` 属性：
- 字段缺失 → `None`
- 字段存在但为空数组 → `Some(ArrayList<String>())`
- 字段存在有值 → `Some(ArrayList<String>(["my_sdk", "util"]))`

### 3.4.4 现有 plugin.yaml 兼容性

**不影响**。现有 plugin.yaml 全部没有 uniqueDeps 字段，解析后 uniqueDeps = None，CordisHostManager 跳过独有依赖处理。完全向后兼容。

---

## 3.5 独有依赖识别（REQ-LW-007）

> **v1.3 实现修正（2026-11-04）**：原设计为 plugingen `--post-build` 钩子；经核实插件发布由
> `package_release` 统一打包，改为**在打包时自动识别**（零新增工具、零新增命令），
> plugingen 仅负责在脚手架模板中写入 `uniqueDeps` 占位。

### 3.5.1 改动位置

| 位置 | 文件 | 作用 |
|------|------|------|
| 脚手架模板 | `src/plugin/tools/plugingen/PluginGenerator.cj`（`writeProcessPluginYaml`） | 生成 `uniqueDeps: []` 占位 |
| 脚手架模板 | `src/plugin/tools/plugingen/CrudPluginGenerator.cj`（`writePluginYaml`） | 同上（写在 AutoCreateCode 区之外，重新生成不覆盖） |
| 自动识别 | `src/scripts/package_release/main.cj`（`handleUniqueDepsForSkill`） | 打包时比对插件构建产物 vs 宿主 bin/ |

### 3.5.2 识别与随包规则（fail-safe）

规则 1.5 会把 `target/release/bin/*.dll` 全部排除，因此**漏声明的独有依赖会导致发布包缺库**。
为此打包时按三条路径处理，保证"既不臃肿、也不缺库"：

```
宿主 bin/ DLL 名字集合 = hostDlls
插件构建产物 DLL 集合  = buildDlls
plugin.yaml 声明集合   = declared（包名 → lib{name}.{dll|so|dylib}）

① 声明 && 宿主已有      → [LW-OK]    不随包（宿主提供）
② 声明 && 宿主没有      → [LW-COPY]  从 libs/{dep}（含 @org 后缀目录）或插件构建目录取，随包
③ 未声明 && 宿主没有    → [LW-AUTO]  自动随包（fail-safe）+ [LW-HINT] 提示补登 uniqueDeps
④ 声明 && libs/ 无源    → [LW-MISS]  告警，留待人工确认
```

**决策依据**：证据表明绝大多数插件只用宿主标准依赖（构建产物 DLL 均为宿主 bin/ 已有副本），
因此 ③ 在实际发布中通常不触发；一旦触发说明该插件确有独有依赖，宁可多带一个 DLL 也不能发布坏包。

### 3.5.3 plugin.yaml 模板增量

```yaml
# 轻量化发布：本插件独有、宿主 bin/ 不提供的仓颉依赖包名列表
# 留空则由 package_release 自动识别并随包
uniqueDeps: []
```

旧版 `plugin.yaml`（无该字段）保持兼容：解析器返回空列表，全部走 ③ 自动识别路径。

---

## 3.6 package_release 增强（REQ-LW-003, REQ-LW-008）

> **v1.3 实现修正（2026-11-04）**：插件打包**已存在**于 `src/scripts/package_release/main.cj`
> （PS-T029 / PS-LRT-01 / PS-SKILLS 三步），无需新建轻量化打包工具，也无需新增 `--lightweight`
> 模式——瘦身改为**默认行为**（排除 DLL 后由 PATH 桥接在运行期解析），并可用 `--strict-lw` 开启严格校验。

### 3.6.1 改动位置（实际）

| 函数 | 行号 | 改动 |
|------|------|------|
| `isExcludedBy` | ≈ L419 | 新增规则 1.5：`target/release/bin/` 下 `.dll/.so/.dylib` 一律排除 |
| `runSkillCopyStep` | ≈ L515 | 签名加 `strictLw`；循环内调用 `handleUniqueDepsForSkill`；末尾调用 `runLightweightVerifyStep` |
| `main` | ≈ L640 | 解析 `--strict-lw` 并传入 |
| 新增 helper | 文件末尾 | `handleUniqueDepsForSkill` / `collectHostProvidedDlls` / `collectDllNamesInDir` / `findUniqueDepSource` / `shipDllToPluginRelease` / `runLightweightVerifyStep` / `formatBytes` |

> `collectHostProvidedDlls` 除扫 `target/release/bin`，还扫 `target/release/<dep>/` 下 DLL——
> 因为 PS-SKILLS 早于 PS-T029 执行，只看 bin/ 会把尚未复制的 cordis 系依赖误判成独有依赖。

### 3.6.2 瘦身裁剪规则

```
白名单技能 skills/{name}/ ：
  规则 1（既有）：target/ 只保留 target/release/bin
  规则 1.5（新增）：target/release/bin/ 下的动态库一律排除
  其它既有规则（.cjo / .log / node_modules / .git …）不变
  ↓ 复制后
  发布包 bin/skills/{name}/target/release/bin/ 仅含 skill_{name}.exe
  （若命中 3.5.2 的 ②③，则额外含已登记的独有依赖 DLL）
```

### 3.6.3 打包后自动校验（REQ-LW-008）

`runLightweightVerifyStep` 独立复查落盘结果：

```
对每个白名单技能：
  若存在 target/release/bin/：
    统计 exe 数、已登记随包 DLL 数、二进制体积
    出现"未登记 DLL" → [LW-VERIFY-FAIL]（判定瘦身被其它步骤绕过）
汇总输出：插件二进制 N 个 / 随包独有 DLL M 个 / 二进制总体积 X MB
校验失败时：默认告警并继续；加 --strict-lw 则中止打包（不产出可能缺库的包）
```

该步骤**只读不写**，不影响 PS-T029（L3 exe 打包）、PS-LRT-01（技能资源）、SHA256SUMS 与 tar.gz 步骤。

### 3.6.4 极简发布包形态（宿主 tar.gz 内）

```
release/bin/skills/my_plugin/
  ├── plugin.yaml                    ← 含 uniqueDeps
  ├── SKILL.md / scripts/ ...        ← 技能资产（PS-LRT-01 既有）
  └── target/release/bin/
      └── skill_my_plugin.exe        ← 唯一二进制，依赖全部由宿主 bin/ + PATH 提供
```

独立插件 zip 分发（`{name}-lightweight-v{version}.zip`）属于未来插件安装器范畴，本次不产出。

---

## 3.7 pluginuninstall 增强（REQ-LW-006）

### 3.7.1 改动位置

文件：`src/plugin/tools/pluginuninstall/pluginuninstall.cj`（现有 CLI 工具）

### 3.7.2 新增第四层清理

现有三层卸载保持不变：
1. 运行时层（CordisHostManager.removePlugin）
2. 静态资产层（删除 bin/skills/{name}/ 和 skills/{name}/）
3. 数据库痕迹层（清理 agent_skills 表记录）

**新增第四层：独有依赖清理**

```
伪代码 uninstall(pluginName):
  // ... 现有三层卸载逻辑不变 ...

  // ★ 第四层：独有依赖清理（REQ-LW-006）
  try:
    lwHelper = LightweightDepHelper()
    pluginEntry = loadPluginManifest(pluginName)

    if (pluginEntry.uniqueDeps is Some(deps)):
      for each depName in deps:
        dllName = lwHelper.resolveDepDllName(depName)
        isHostDll = lwHelper.isDepInHostManifest(depName)

        if (isHostDll):
          // 宿主自身 DLL → 保护，跳过
          continue

        // 更新引用计数
        refCount = lwHelper.decRefCount(depName, pluginName)

        if (refCount == 0):
          // 归零 → 删除
          dllPath = Path.combine(hostBin, dllName)
          try File.remove(dllPath):
            println("清理独有依赖 DLL: ${dllName}")
          catch:
            println("警告: DLL 被占用无法删除 ${dllName}，建议重启宿主后手动清理")
        else:
          println("独有依赖 ${dllName} 仍被其他 ${refCount} 个插件使用，跳过删除")

      lwHelper.saveRefCount(refFile)
```

---

# 4. 跨平台设计

## 4.1 DLL 搜索路径 API 映射

| 平台 | PATH 设置方法 | 等价 SetDllDirectory | 环境变量名 |
|------|-------------|---------------------|-----------|
| **Windows** | `ProcessStartInfo.EnvironmentVariables["PATH"] = newPath` | `kernel32!SetDllDirectoryW(path)` | `PATH` |
| **Linux** | `ProcessStartInfo.EnvironmentVariables["LD_LIBRARY_PATH"] = newPath` | 无精确等价（用 `LD_LIBRARY_PATH` 或 rpath） | `LD_LIBRARY_PATH` |
| **macOS** | `ProcessStartInfo.EnvironmentVariables["DYLD_LIBRARY_PATH"] = newPath` | 无精确等价（用 `@executable_path` rpath） | `DYLD_LIBRARY_PATH` |

## 4.2 LightweightDepHelper 跨平台抽象

```cj
// 跨平台平台枚举
public enum Platform { Windows, Linux, MacOS }

// 不同平台的 dll 文件名后缀
func resolveDepDllName(depName: String): String {
    return match (this.platform) {
        case Platform.Windows => "lib${depName}.dll"
        case Platform.Linux   => "lib${depName}.so"
        case Platform.MacOS   => "lib${depName}.dylib"
    }
}

// 跨平台 DLL 搜索目录设置
func setDllSearchDir(hostBinPath: String): Bool {
    return match (this.platform) {
        case Platform.Windows => this.winSetDllDirectory(hostBinPath)  // FFI 调 kernel32
        case Platform.Linux   => this.linuxSetLibPath(hostBinPath)     // 设置 LD_LIBRARY_PATH 到当前进程
        case Platform.MacOS   => this.macosSetLibPath(hostBinPath)     // 设置 DYLD_LIBRARY_PATH
    }
}
```

## 4.3 Cordis PluginEntry env 设置跨平台

cordis `PluginEntry` 的 `setEnv(key, value)` 是跨平台统一 API——无论 Windows / Linux / macOS，cordis 都会把子进程的环境变量设为指定值。**PATH / LD_LIBRARY_PATH / DYLD_LIBRARY_PATH 的选择由 CordisHostManager 根据当前平台决定**。

```cj
func buildChildProcessPath(origPath: String): String {
    let hostBin = this.getHostBinPathOrPanic()
    return match (this.platform) {
        case Platform.Windows => "${hostBin};${origPath}"
        case Platform.Linux   => "${hostBin}:${origPath}"
        case Platform.MacOS   => "${hostBin}:${origPath}"
    }
}
```

---

# 5. 数据设计

## 5.1 lightweight-manifest.json（REQ-LW-003；v1.3 本期不产出，预留）

> **实现状态**：本期**不生成**该文件。宿主运行期直接从 `plugin.yaml` 读 `uniqueDeps`；
> 独立插件 zip 分发归未来"插件安装器"（见 installer-integration-analysis.md §5）。
> 以下 schema 仅作预留，避免未来重复设计。

发布包内元数据（预留），由未来插件安装器生成。

```json
{
  "name": "codelabs",
  "mode": "process",
  "binary": "skill_codelabs.exe",
  "runtimeDeps": ["cordis_core", "cordis_plugin", "jsonrpc", "jsonvalue"],
  "uniqueDeps": [],
  "schemaVersion": 1
}
```

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| name | string | 是 | 插件名，与 plugin.yaml 一致 |
| mode | string | 是 | process / sync |
| binary | string | 是 | 发布包中二进制文件名 |
| runtimeDeps | string[] | 是 | 宿主 bin/ 中已有的依赖包名列表 |
| uniqueDeps | string[] | 是 | 宿主 bin/ 中没有的独有依赖包名列表 |
| schemaVersion | int | 是 | 固定 1 |

## 5.2 plugin-unique-deps.json（REQ-LW-005, REQ-LW-006）

宿主 bin/ 同级目录的引用计数文件。

```json
{
  "depRefs": {
    "my_plugin_sdk": ["skill_a", "skill_b"],
    "special_util": ["skill_a"]
  },
  "depsInManifest": [
    "plugin_spi", "f_orm", "f_base", "cangjie-runtime",
    "json4cj", "yaml4cj", "magic.core", "magic.agent"
  ],
  "schemaVersion": 1
}
```

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| depRefs | object | 是 | key = 依赖包名，value = 使用该依赖的插件名数组 |
| depsInManifest | string[] | 是 | 宿主自身安装清单中的 DLL 名（卸载时保护） |
| schemaVersion | int | 是 | 固定 1 |

**depRefs 引用计数语义**：数组长度即为引用计数。`["skill_a", "skill_b"]` 表示被 2 个插件使用。

---

# 6. 安全设计

## 6.1 SetDllDirectory 安全风险缓解

Windows SetDllDirectory 会禁用 Safe DLL Search Mode。缓解措施：

1. **宿主启动时调 `SetDllDirectoryW(L"")` 清空当前目录搜索**（宿主初始化的额外一步，在 PluginDylibLoader.initializeDllSearch() 之前调）
2. **只添加宿主 bin 一个可信目录**，插件目录不加入搜索路径
3. **宿主 bin 目录由安装器写入**，信任安装器权限

## 6.2 PATH 顺序安全

CordisHostManager 设置 PATH 时，**宿主 bin 在最前**，宿主的 System32 / Windows / PATH 原始内容在后面。插件目录和 CWD 不在 PATH 中。

## 6.3 独有依赖 DLL 完整性

独有依赖 DLL 从开发环境复制到宿主 bin/ 时：
- 先校验开发环境源文件存在
- 不覆盖宿主 bin/ 已有文件（File.Exists → 跳过）
- 安装器层面可校验 hash（可选增强）

---

# 7. 部署设计

## 7.1 PC 客户端安装后启动流程

```
agentskills-runtime.exe 启动
  │
  ├─ fountain App.run()
  ├─ PluginHostManager.init()
  │   ├─ PluginDylibLoader(registry)
  │   └─ PluginDylibLoader.initializeDllSearch()    ← SetDllDirectory(hostBin)
  │
  ├─ PluginHostManager.loadAll(list)
  │   ├─ sync 轨反射加载
  │   ├─ dylib 轨 PluginDylibLoader.loadFromDylib() ← 自动受益 SetDllDirectory
  │   └─ process 轨 CordisHostManager.loadProcessPlugins()
  │       ├─ prepareLightweightFor(entry)           ← 独有依赖就绪检查 + 复制
  │       ├─ toCordisEntry(entry)                    ← PATH 设置到 env
  │       └─ cordisHost.reconcileDesired()           ← 子进程启动，OS DLL 搜索命中宿主 bin/
  │
  └─ 进入主事件循环
```

## 7.2 插件安装流程（极简发布包）

```
1. 把 my_plugin-lightweight-v1.0.0.zip 解压到 runtime/.../skills/my_plugin/
   得到:
     skills/my_plugin/plugin.yaml
     skills/my_plugin/skill_my_plugin.exe
     skills/my_plugin/SKILL.md

2. 宿主启动或 CordisHostManager.reconcile() 触发
   ├─ PluginDiscoveryService 发现 plugin.yaml
   ├─ PluginHostManager 识别为 mode=process
   ├─ CordisHostManager.loadProcessPlugins()
   │   ├─ prepareLightweightFor(entry)
   │   │   └─ uniqueDeps=["my_plugin_sdk"]
   │   │       └─ 宿主 bin/ 没有 → 从开发环境 libs/my_plugin_sdk/ 复制到宿主 bin/
   │   ├─ toCordisEntry(entry)
   │   │   └─ PATH = 宿主bin + 原PATH
   │   └─ cordisHost.launchPlugin(entry)
   │       └─ OS 启动子进程，从宿主 bin/ 加载所有依赖 DLL

3. 插件正常运行
```

## 7.3 插件卸载流程（pluginuninstall）

```
pluginuninstall --name my_plugin --purge

第一层（运行时层）:
  CordisHostManager.deactivateProcessPlugin("my_plugin")
  → cordisHost.removePlugin("my_plugin") → 子进程被 terminate

第二层（静态资产层）:
  删除 runtime/.../skills/my_plugin/ 目录

第三层（数据库痕迹层）:
  清理 agent_skills 表中 my_plugin 记录

★ 第四层（独有依赖清理）:
  读 plugin.yaml uniqueDeps = ["my_plugin_sdk"]
  读 plugin-unique-deps.json → depRefs["my_plugin_sdk"] = ["my_plugin", "another_plugin"]
  decRefCount → depRefs["my_plugin_sdk"] = ["another_plugin"]
  引用计数 = 1 (不归零) → 保留 DLL
  写回 plugin-unique-deps.json
```

---

# 8. 改动清单汇总

## 8.1 新增文件

| 文件路径 | 说明 |
|---------|------|
| `src/plugin/lightweight_dep_helper.cj` | 宿主侧轻量依赖助手类（跨平台） |
| `specs/plugin-lightweight/spike-1/` | Spike-1 验证产物（已落） |

## 8.2 修改文件

| 文件路径 | 改动点 | 影响范围 |
|---------|--------|---------|
| `src/plugin/cordis_host_manager.cj` | init() 增 lwHelper；新增 prepareLightweightFor()；toCordisEntry() 增 PATH 设置；loadProcessPlugins() 增轻量桥接调用 | ~30 行 |
| `src/plugin/plugin_dylib_loader.cj` | init() 增 lwHelper；新增 initializeDllSearch()；loadFromDylib() 异常日志增强 | ~20 行 |
| plugin.yaml 解析类（待定位） | PluginManifestEntry 增 uniqueDeps 字段 | ~5 行 |
| `src/plugin/tools/plugingen/` | 两个脚手架模板写入 `uniqueDeps: []` 占位 | ~10 行 |
| `src/plugin/tools/pluginuninstall/pluginuninstall.cj` | 增第四层独有依赖清理逻辑 | ~50 行 |
| `src/scripts/package_release/main.cj` | 规则 1.5 + 独有依赖"声明优先/自动兜底"随包 + 打包后校验 | ~160 行 |

## 8.3 不改动文件

| 文件路径 | 原因 |
|---------|------|
| `src/plugin/plugin_discovery_service.cj` | 插件发现逻辑不变 |
| `libs/plugin-spi/` | 稳定契约层不动 |
| 所有现有 skills/* 插件目录 | 编译流程不变，cjpm.toml 不变 |
| `cjpm.toml`（根目录） | 不新增任何轻量化字段 |
| 宿主 exe 入口文件 | 只增初始化调用，不增逻辑 |

---

# 9. 附录

## 9.1 Spike-1 验证结果对 design 的支撑

| 验证项 | 结果 | design 引用 |
|--------|------|-----------|
| 子进程 PATH 继承父进程设置 | ✅ PASS（场景 B） | §3.2.1 toCordisEntry PATH 设置 |
| SetDllDirectory 进程内生效 | ✅ PASS（场景 C） | §3.3 initializeDllSearch |
| PATH 设置 DLL 搜索路径命中 | ✅ 100% 加载成功 | §2.3 组件交互 |
| DLL 加载地址跨场景一致 | ✅ B 和 C 地址相同 | 证明两种路径桥接殊途同归 |

## 9.2 参考文档

| 文档 | 位置 |
|------|------|
| research.md | 本工程 research 步产物 |
| spec.md | 本工程 spec 步产物 |
| SPIKE-1-RESULT.md | Spike-1 验证报告 |
| plugin-system/spec.md v3.3 | 插件系统主干规范 |
| plugin-system/design.md | 插件系统主干设计 |
| CordisHostManager 源码 | src/plugin/cordis_host_manager.cj |
| PluginDylibLoader 源码 | src/plugin/plugin_dylib_loader.cj |
| pluginuninstall 源码 | src/plugin/tools/pluginuninstall/pluginuninstall.cj |
| Windows DLL 搜索顺序 | https://learn.microsoft.com/en-us/windows/win32/dlls/dynamic-link-library-search-order |
| SetDllDirectory | https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-setdlldirectoryw |

## 9.3 变更历史

| 版本 | 日期 | 变更说明 |
|------|------|---------|
| 1.0 | 2026-11-03 | 初始版本，基于 Spike-1 通过 + spec 确认 |

---

**design.md 结束 — 等待 gate-design 闸口决策**
