# spec.md —— 插件轻量化方案需求规格

> **工程 ID**: plugin-lightweight
> **阶段**: spec（SDD step 2）
> **版本**: v1.0
> **前置文档**: [research.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/research.md)（已确认）、[SPIKE-1-RESULT.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/spike-1/SPIKE-1-RESULT.md)（Spike-1 通过）
> **关联主干**: `.codeartsdoer/specs/plugin-system/spec.md` v3.3（不推翻，增量增强）
> **状态**: Draft — 待 gate-spec 闸口确认

---

# 1. 组件定位

## 1.1 核心职责

本组件负责让 agentskills-runtime 的技能融合插件在发布和安装过程中**不重复携带宿主已有的运行时依赖 DLL**，实现"插件只携带自身二进制产物"的极简发布形态。

## 1.2 核心输入

1. **插件开发者** —— 在 `skills/{name}/` 目录中运行 `plugingen` 脚手架生成、`cjpm build` 编译插件
2. **宿主 runtime** —— CordisHostManager 启动 L3 进程插件、PluginDylibLoader 加载 L2 动态库插件时，提供 DLL 搜索路径桥接
3. **插件安装流程** —— 极简发布包（只有二进制）被安装到宿主环境时，触发运行时依赖路径配置
4. **插件卸载流程** —— pluginuninstall 对称清理安装期引入的独有依赖

## 1.3 核心输出

1. **极简发布包** —— `{name}.exe`（L3）或 `lib{name}.dll`（L2），零依赖 DLL
2. **DLL 搜索路径配置** —— PATH / SetDllDirectory 设置，让 OS 从宿主 bin/ 加载依赖
3. **独有依赖 runtime/bin 复制** —— 插件独有的、宿主没有的 DLL，安装时复制到宿主 bin/
4. **plugin.yaml schema 扩展** —— `uniqueDeps` 字段声明独有依赖
5. **轻量发布元数据（预留）** —— `lightweight-manifest.json` 记录 runtimeDeps / uniqueDeps（本期不产出，依赖清单改读宿主 `pc-install-manifest.json`）

## 1.4 职责边界

**本组件负责：**
- L3 进程隔离轨（mode=process）的 DLL 搜索路径桥接
- L2 动态库轨（mode=sync + PackageInfo.load）的 DLL 搜索路径配置
- 发布包裁剪（package_release 增强）
- 独有依赖识别、安装期复制、卸载期清理（带引用计数）
- plugin.yaml schema 扩展（uniqueDeps 字段）
- 打包期自动识别独有依赖并随包（声明优先 + 自动兜底）

**本组件不负责：**
- L1 内嵌轨（与宿主编译期绑定，不在轻量化范畴）
- 仓颉 cjpm 编译器改造（编译期全依赖是硬约束，见 research.md 附录 B）
- WASM 沙箱插件（另一条技术路线）
- 插件市场（与轻量化无关）
- Windows/macOS 符号链接 / 硬链接机制（v1.0 用文件复制，后续可评估）

---

# 2. 领域术语

**运行时依赖**
: 插件二进制在运行时需要加载的 DLL/SO/DYLIB 文件。包括仓颉标准库、fountain 框架、plugin-spi、json4cj 等。

**宿主 bin 目录**
: PC 客户端安装后的 `runtime/{platform}/release/bin/` 目录，包含所有宿主已编译好的运行时依赖 DLL。本方案的核心"依赖来源"。

**极简发布包**
: 只包含插件自身二进制产物（`.exe` 或 `.dll` / `.so` / `.dylib`），不携带任何运行时依赖 DLL 的发布产物。

**独有依赖**
: 插件声明的、宿主 bin/ 中没有的仓颉依赖包。这类依赖在安装时需要被复制到宿主 bin/，卸载时带引用计数清理。

**L3 进程隔离轨**
: `plugin.yaml` 中 `mode: process` 的插件，编译产物为独立可执行文件（`.exe` / ELF），宿主通过 CordisHostManager 启动子进程运行。

**L2 动态库轨**
: `plugin.yaml` 中 `mode: sync` 的插件，编译产物为动态库（`.dll` / `.so` / `.dylib`），宿主通过 `PackageInfo.load()` 在自身进程内加载。

**DLL 搜索路径桥接**
: 通过 Windows `SetDllDirectory()` 或 PATH 环境变量设置，让 OS 在 DLL 搜索顺序中命中宿主 bin/ 目录的技术手段。Spike-1 已验证可行。

**lightweight-manifest.json**
: 预留的发布元数据文件（记录 `runtimeDeps` 与 `uniqueDeps`）。本期不产出，运行时依赖清单一律读宿主安装目录的 `pc-install-manifest.json`。

**引用计数**
: 用于防止多个插件共享同一个独有依赖 DLL 时，卸载其中一个插件误删 DLL 的机制。安装时 +1，卸载时 -1，归零才真正删除。

---

# 3. 角色与边界

## 3.1 核心角色

**插件开发者**
: 使用 plugingen 脚手架生成插件、在技能目录中 cjpm build 编译、发布到宿主环境的开发者。期望"编译流程不变，发布包瘦身"。

**宿主 runtime（CordisHostManager）**
: L3 轨插件的进程生命周期管理器。增强职责：启动子进程前设置 PATH 环境变量。

**宿主 runtime（PluginDylibLoader）**
: L2 轨动态库的加载器。增强职责：宿主启动时一次性调用 SetDllDirectory 注册搜索目录。

**包发布工具（package_release）**
: 负责收集插件编译产物打包发布。增强职责：轻量化裁剪模式，只收集二进制，跳过依赖 DLL。

**插件卸载工具（pluginuninstall）**
: 对称的插件卸载工具。增强职责：清理独有依赖 DLL（带引用计数）。

## 3.2 外部系统

**agentskills-runtime PC 客户端**
: 已安装的宿主运行时环境，其 `bin/` 目录是运行时依赖 DLL 的唯一来源。

**plugingen 脚手架工具**
: 现有确定性代码生成工具，v1.0 继续使用，plugin.yaml 模板新增 `uniqueDeps` 占位字段（打包期由 package_release 消费，不回写）。

**cjpm 编译器**
: 仓颉官方构建工具。**不变更**，编译期全依赖声明是硬约束。

## 3.3 交互上下文

```plantuml
@startuml
!theme plain
skinparam shadowing false
skinparam packageStyle rectangle

actor "插件开发者" as Dev
participant "plugingen" as PG
participant "cjpm" as CJ
participant "package_release" as PR
participant "宿主 runtime\n(CordisHostManager)" as CHM
participant "宿主 runtime\n(PluginDylibLoader)" as PDL
participant "pluginuninstall" as PU
participant "PC 客户端安装目录\n(runtime/bin/)" as Bin
participant "极简发布包" as Pkg

Dev -> PG: 生成脚手架（不变）
PG -> CJ: cjpm.toml（完整依赖）
Dev -> CJ: cjpm build（不变）
CJ -> Pkg: 二进制产物
PR -> Pkg: 裁剪依赖，只留二进制

== 安装 ==
CHM -> Bin: 读取 PATH / SetDllDirectory\n独有依赖处理
CHM -> Pkg: 启动/加载插件
Pkg -> Bin: 从宿主 bin/ 加载依赖 DLL

== 卸载 ==
Dev -> PU: 卸载插件
PU -> Bin: 清理独有依赖\n（引用计数归零才删）

@enduml
```

---

# 4. DFX 约束

## 4.1 性能

- **插件冷启动延迟增加**：DLL 搜索路径桥接引入的额外开销必须 **< 50ms**（实测 PATH 设置 + SetDllDirectory 均为纳秒级，实际瓶颈在 OS DLL 加载本身）
- **独有依赖复制耗时**：单个独有依赖 DLL（通常 < 5MB）的复制必须 **< 1s**
- **宿主启动额外耗时**：PluginDylibLoader 初始化 SetDllDirectory 必须 **< 10ms**

## 4.2 可靠性

- **DLL 搜索路径桥接必须跨平台稳定**：Windows (PATH + SetDllDirectory)、Linux (LD_LIBRARY_PATH)、macOS (DYLD_LIBRARY_PATH) 三平台分别验证
- **PATH 设置必须原子性传递到子进程**：CordisHostManager 通过 `ProcessStartInfo.EnvironmentVariables` 显式设置，不依赖环境继承
- **独有依赖卸载必须安全**：引用计数不为零时禁止删除 DLL；误删宿主自带 DLL 必须被权限或软保护拦截

## 4.3 安全性

- **SetDllDirectory 安全风险**：宿主启动时调用 `SetDllDirectoryW(L"")` 禁用当前目录搜索，降低 DLL 劫持风险（见 research.md R-01 缓解措施）
- **PATH 顺序必须宿主 bin 在前**：插件目录和 CWD 在 PATH 中必须排在宿主 bin 之后
- **独有依赖 DLL 完整性校验**：安装复制时可校验文件大小 / hash，防止被篡改

## 4.4 可维护性

- **轻量化配置可观测**：宿主日志必须明确输出"DLL 搜索路径已配置"、"独有依赖 X 个已就绪"等状态
- **引用计数文件可导出**：plugin-unique-deps.json 必须是可读的 JSON，pluginuninstall / 管理员可手动检查
- **Spike-2 / Spike-3 后续可自动化**：极简发布包端到端验证应能被 CI pipeline 跑通

## 4.5 兼容性

- **旧版发布包向后兼容**：携带完整依赖 DLL 的旧版发布包，宿主必须继续能加载（PATH/SetDllDirectory 不破坏原有加载路径）
- **跨平台路径差异**：Windows DLL / Linux SO / macOS DYLIB 的搜索路径设置差异必须抽象到统一接口
- **仓颉编译流程零侵入**：cjpm.toml 中不新增任何轻量化相关字段，编译期感知不到运行时路径桥接

---

# 5. 核心能力

## 5.1 REQ-LW-001：L3 进程轨 DLL 搜索路径桥接

### 5.1.1 业务规则

1. **宿主 bin 路径必须自动推导**：CordisHostManager 在启动 L3 插件子进程前，必须从宿主可执行文件（agentskills-runtime.exe）所在目录推导 `runtime/bin/` 的绝对路径，不得硬编码。
   a. 验收条件：宿主安装目录非默认路径 → PATH 设置自动命中正确的 bin/ 目录

2. **PATH 必须宿主 bin 在前**：设置给子进程的 PATH 必须以宿主 bin 为第一元素，再接原有 PATH。
   a. 验收条件：PATH = `hostBin;原PATH` → OS DLL 搜索顺序先命中宿主 bin

3. **PATH 必须显式传递**：通过 `ProcessStartInfo.EnvironmentVariables["PATH"]` 显式设置，不依赖父进程 PATH 继承。
   a. 验收条件：即使父进程 PATH 被污染或缺失，子进程 PATH 仍包含宿主 bin

4. **独有依赖必须先行处理**：启动插件前，先检查 plugin.yaml 的 uniqueDeps 字段、确保独有依赖 DLL 已就位。
   a. 验收条件：uniqueDeps 中的 DLL 在宿主 bin/ 不存在 → 先尝试复制再启动；复制失败 → 报错终止

### 5.1.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "CordisHostManager" as CHM
participant "plugin.yaml" as YAML
participant "独有依赖处理" as UNIQUE
participant "子进程启动" as SPAWN
participant "OS DLL 搜索" as OS

CHM -> YAML: 读 uniqueDeps 字段
CHM -> UNIQUE: 处理独有依赖（如有）
alt 有独有依赖
  UNIQUE -> UNIQUE: 检查宿主 bin/ 是否已有
  alt 没有
    UNIQUE -> UNIQUE: 从开发环境 libs/ 复制 DLL 到宿主 bin/
  end
end
CHM -> SPAWN: 构造 PATH = hostBin + ";" + 原PATH
CHM -> SPAWN: ProcessStartInfo.EnvironmentVariables["PATH"] = newPath
CHM -> SPAWN: spawn(pluginCommand)
SPAWN -> OS: 子进程启动
OS -> OS: DLL 搜索顺序命中宿主 bin/
OS -> OS: 加载 fountain/plugin-spi/json4cj 等依赖
@enduml
```

### 5.1.3 异常场景

1. **宿主 bin 路径推导失败**
   a. 触发条件：agentskills-runtime.exe 所在目录结构异常或缺少 runtime/bin/
   b. 系统行为：抛 `LwConfigException`，host.db 返回启动失败，stderr 输出完整诊断
   c. 用户感知：CordisHostManager reconcile 循环检测到启动失败，SSE 推送给前端

2. **独有依赖 DLL 缺失且无法复制**
   a. 触发条件：uniqueDeps 中的 DLL 在宿主 bin/ 不存在，且开发环境 libs/ 中也找不到
   b. 系统行为：终止启动流程，stderr 输出 `"缺少独有依赖: {depName}"`，SSE 推送错误
   c. 用户感知：前端看到插件启动失败的 toast 通知

3. **PATH 被截断（超长 PATH）**
   a. 触发条件：宿主原 PATH 已接近 32767 字符 Windows 上限，追加 hostBin 后超限
   b. 系统行为：提前检测 PATH 长度，超限则报错并提示用户清理 PATH
   c. 用户感知：启动失败，stderr 输出 PATH 长度超限提示

---

## 5.2 REQ-LW-002：L2 动态库轨 DLL 搜索路径配置

### 5.2.1 业务规则

1. **宿主启动时一次性 SetDllDirectory**：PluginDylibLoader 在初始化阶段（宿主启动流程中），必须调用一次 `SetDllDirectory(hostBinPath)` 注册宿主 bin 为 DLL 搜索目录。
   a. 验收条件：宿主启动后，所有 PackageInfo.load() 调用自动受益

2. **SetDllDirectory 必须在 PluginDylibLoader 初始化阶段执行**：不得延迟到第一次 PackageInfo.load 调用时，也不得分散多处调用。
   a. 验收条件：宿主启动日志中只有一条"DLL 搜索目录已设置"输出

3. **L2 轨独占一个搜索目录**：PluginDylibLoader 注册的搜索目录就是宿主 bin 目录，不再追加其他目录。
   a. 验收条件：SetDllDirectory 调用参数是 `hostBinPath`，不拼其他子目录

### 5.2.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "宿主启动流程" as HOST
participant "PluginDylibLoader" as PDL
participant "SetDllDirectory" as API
participant "PackageInfo.load" as LOAD
participant "OS DLL 搜索" as OS

HOST -> PDL: initialize()
PDL -> PDL: getHostBinPath()
PDL -> API: SetDllDirectoryW(hostBinPath)
API --> PDL: true

... 后续首次加载插件 ...

HOST -> LOAD: PackageInfo.load("libskill_entity")
LOAD -> OS: 加载 libskill_entity.dll
OS -> OS: 按 DLL 搜索顺序查找依赖 DLL
OS -> OS: SetDllDirectory 注册目录命中
OS -> OS: 从宿主 bin/ 加载 fountain/plugin-spi 等依赖
@enduml
```

### 5.2.3 异常场景

1. **SetDllDirectory 返回 false**
   a. 触发条件：hostBinPath 无效、权限不足、Windows API 内部错误
   b. 系统行为：记录 stderr 警告（不终止宿主启动），后续 PackageInfo.load 依赖 DLL 可能失败
   c. 用户感知：插件加载失败，SSE 推送 PluginLoadException

2. **其他模块抢先调 SetDllDirectory**
   a. 触发条件：fountain 初始化或其他宿主模块在 PluginDylibLoader 之前调了 SetDllDirectory
   b. 系统行为：PluginDylibLoader 再次调用会覆盖，最终搜索目录是宿主 bin——**不视为异常**
   c. 用户感知：无

---

## 5.3 REQ-LW-003：发布包轻量化裁剪

### 5.3.1 业务规则

1. **只保留插件二进制**：package_release 的默认技能复制路径（无额外开关）通过 `isExcludedBy` 规则 1.5 排除 `target/release/bin/` 下所有 `.dll` / `.so` / `.dylib`，L3 的 `skill_{name}.exe` 与技能资产（SKILL.md、plugin.yaml、scripts、资源）照常复制。
   a. 验收条件：发布 staging 的 `skills/**/target/release/bin/` 下 DLL 数量为 0，exe 数量与白名单插件数一致

2. **两份副本口径一致**：`target/release/bin/skills`（运行时工作目录）与 `target/release/skills`（同级副本）都必须只含 exe 与资产。
   a. 验收条件：两份目录的 DLL 数量均为 0

3. **不新增打包开关**：瘦身是默认行为，不引入 `--lightweight`；PS-T029（L3 exe 打包）、PS-LRT-01（技能资源）、宿主 DLL 复制、SHA256SUMS 与 tar.gz 保持不变。
   a. 验收条件：日志四步齐全，`Total DLLs copied` 与裁剪前同量级（宿主依赖仍完整进包）

4. **不产出 lightweight-manifest.json**：本期依赖清单一律从宿主安装目录的 `pc-install-manifest.json` 与 plugin.yaml 读取（见 §6.2）。
   a. 验收条件：发布包内不出现 `lightweight-manifest.json`，且宿主启动不受影响

### 5.3.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "package_release" as PR
participant "skills/{name}/" as SRC
participant "规则 1.5 (isExcludedBy)" as RULE
participant "target/release staging" as STG

PR -> SRC: 遍历白名单技能目录
PR -> RULE: 判定每个文件是否排除
RULE -> RULE: target/release/bin/*.dll|*.so|*.dylib → 排除
PR -> STG: 复制 exe + SKILL.md + plugin.yaml + scripts + 资源
PR -> STG: 独有依赖按 REQ-LW-007 单独随包
PR -> PR: 末尾执行 REQ-LW-008 轻量化校验
@enduml
```

### 5.3.3 异常场景

1. **技能目录缺失**
   a. 触发条件：白名单里的技能在 `skills/` 下不存在
   b. 系统行为：打印 `[WARN]` 并跳过，计入"缺失"计数，不终止打包
   c. 用户感知：日志出现缺失数量，其余技能照常发布

2. **plugin.yaml 缺失或无 uniqueDeps**
   a. 触发条件：旧插件没有 plugin.yaml，或未声明 `uniqueDeps`
   b. 系统行为：按 REQ-LW-007 的自动识别兜底路径处理，不报错
   c. 用户感知：日志出现 `[LW-AUTO]` / `[LW-HINT]` 提示补登

3. **构建产物中找不到独有依赖源**
   a. 触发条件：声明了 uniqueDeps，但 `libs/<dep>` 与插件构建目录都没有对应 DLL
   b. 系统行为：打印 `[LW-MISS]` 警告，继续打包
   c. 用户感知：需要人工确认该依赖来源，避免发布缺库包

---

## 5.4 REQ-LW-004：plugin.yaml 新增 uniqueDeps 字段

### 5.4.1 业务规则

1. **uniqueDeps 是字符串数组**：plugin.yaml 的 uniqueDeps 字段必须是 YAML 数组，每个元素是依赖包的名称字符串（如 `"my_special_sdk"`）。
   a. 验收条件：yaml.safe_load 解析后是 List<String> 类型

2. **uniqueDeps 可空**：宿主没有独有依赖时，uniqueDeps 可以省略或为空数组。
   a. 验收条件：无 uniqueDeps 字段 → CordisHostManager 跳过独有依赖处理

3. **uniqueDeps 语义**：声明的是"除了宿主 bin/ 中已有的依赖之外，插件还需要的依赖包"。宿主 bin/ 中已有的 fountain、plugin-spi、json4cj 等**不应**出现在 uniqueDeps 中。
   a. 验收条件：package_release 在打包期会把声明项与宿主 bin/ 的 DLL 集合比对，宿主已有的打印 `[LW-OK]` 且不随包

4. **uniqueDeps 是运行时语义**：只声明有 DLL 产物的依赖，不声明纯源码/头文件依赖（这类依赖运行时不需要 DLL）。
   a. 验收条件：uniqueDeps 中的每个元素都能在宿主 bin/ 找到对应的 `lib{name}.dll`（或安装期复制后能找到）

### 5.4.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "plugingen" as PG
participant "开发者" as DEV
participant "plugin.yaml" as YAML
participant "package_release" as PR
participant "宿主 bin/" as BIN

PG -> YAML: 生成脚手架（uniqueDeps: [] 占位，保护区外）
DEV -> YAML: 手写独有依赖包名
DEV -> DEV: cjpm build（产物含依赖 DLL）
PR -> YAML: 打包期读 uniqueDeps
PR -> BIN: 比对宿主已有 DLL
PR -> PR: 宿主已有 → [LW-OK]；宿主没有 → [LW-COPY] 随包
PR -> PR: 未声明但构建产物有 → [LW-AUTO] 兜底随包
@enduml
```

### 5.4.3 异常场景

1. **开发者显式声明的 uniqueDeps 与实际不符**
   a. 触发条件：开发者手写 uniqueDeps 字段，包含了宿主已有的依赖
   b. 系统行为：打包期识别为宿主依赖，打印 `[LW-OK]`，不随包、不改写 plugin.yaml
   c. 用户感知：日志可核对每个声明项的处理结果

2. **uniqueDeps 中的依赖包不存在**
   a. 触发条件：声明了一个在 libs/ 中不存在的依赖包名
   b. 系统行为：安装期尝试复制时失败，启动被终止
   c. 用户感知：插件启动失败，SSE 推送错误

---

## 5.5 REQ-LW-005：独有依赖安装期自动处理

### 5.5.1 业务规则

1. **启动前处理**：CordisHostManager 在 spawn 子进程（L3）或 PackageInfo.load（L2）**之前**，必须检查 uniqueDeps 中的每个依赖是否在宿主 bin/ 已有对应 DLL。
   a. 验收条件：检查在 DLL 搜索路径设置之前完成

2. **自动复制**：若宿主 bin/ 没有该 DLL，CordisHostManager 必须尝试从开发环境 `libs/{depName}/target/release/bin/lib{depName}.dll` 复制到宿主 bin/。
   a. 验收条件：复制成功 → 该 DLL 出现在宿主 bin/ 下；复制失败 → 报错终止

3. **文件已存在不覆盖**：若宿主 bin/ 已有同名 DLL，**禁止覆盖**——视为该独有依赖已被其他插件或宿主自身安装。
   a. 验收条件：`File.Exists` 检查返回 true → 跳过复制，进入下一个依赖

4. **更新引用计数**：每次成功复制后，更新 `plugin-unique-deps.json` 中的引用计数（见 REQ-LW-006）。
   a. 验收条件：安装完成后 plugin-unique-deps.json 记录哪些依赖被哪些插件使用

### 5.5.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "CordisHostManager" as CHM
participant "plugin.yaml" as YAML
participant "宿主 bin/" as BIN
participant "libs/{dep}/" as LIBS
participant "plugin-unique-deps.json" as REF

CHM -> YAML: 读 uniqueDeps
loop 每个 uniqueDep
  CHM -> BIN: 检查 lib{dep}.dll 是否存在
  alt 不存在
    CHM -> LIBS: 查找 target/release/bin/lib{dep}.dll
    alt 找到
      CHM -> BIN: 复制 DLL
      CHM -> REF: 引用计数 +1 (pluginName → depName)
    else 没找到
      CHM -> CHM: 报错终止
    end
  else 已存在
    CHM -> REF: 引用计数 +1 (pluginName → depName)
  end
end
CHM -> CHM: 继续 DLL 搜索路径设置 + spawn
@enduml
```

### 5.5.3 异常场景

1. **复制目标 DLL 被占用**
   a. 触发条件：宿主 bin/ 中已有同名 DLL 且被其他进程锁定
   b. 系统行为：跳过复制（因为文件已存在），直接进入引用计数更新阶段
   c. 用户感知：无异常（视为已有即可）

2. **复制时权限不足**
   a. 触发条件：宿主 bin/ 目录权限不足（如 Windows UAC）
   b. 系统行为：报错终止启动，stderr 输出"无法写入宿主 bin 目录，请检查权限"
   c. 用户感知：插件启动失败，SSE 推送权限错误

3. **plugin-unique-deps.json 损坏**
   a. 触发条件：JSON 文件格式错误或被手动篡改
   b. 系统行为：重新生成（以当前实际安装状态为准），stderr 输出警告
   c. 用户感知：功能正常，日志有警告

---

## 5.6 REQ-LW-006：pluginuninstall 对称清理独有依赖

### 5.6.1 业务规则

1. **三层卸载保持不变 + 新增第四层**：现有 pluginuninstall 的三层卸载（运行时层 → 静态资产层 → 数据库痕迹层）**必须保留原样**，独有依赖清理是**第四层**，附加在三层之后。
   a. 验收条件：旧版三层卸载的所有行为不受影响

2. **读引用计数文件**：卸载时必须先读取宿主 bin/ 同级目录下的 `plugin-unique-deps.json`，找到当前插件声明的所有 uniqueDep，查询其引用计数。
   a. 验收条件：能正确查出 depName → 依赖者插件列表的映射

3. **引用计数归零才删除 DLL**：如果某个 uniqueDep 的引用计数归零（只有当前插件在用），才允许删除宿主 bin/ 下的对应 DLL；否则保留。
   a. 验收条件：A、B 两个插件共用 depX → 卸载 A → depX 保留 → 卸载 B → depX 被删除

4. **更新引用计数**：每次卸载时，先从引用计数中移除当前插件的记录。
   a. 验收条件：卸载后 plugin-unique-deps.json 中不再出现当前插件名

5. **被宿主/其他系统使用的 DLL 不删除**：如果一个 uniqueDep 同时被宿主自身使用（而非仅被插件声明），卸载时**禁止**删除该 DLL。这个判断通过"该 DLL 在宿主原始安装清单中存在"来识别。
   a. 验收条件：宿主 bin/ 安装清单中有 libplugin_spi.dll → 任何插件卸载都不会删除 plugin-spi DLL

### 5.6.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "pluginuninstall" as PU
participant "三层卸载流程" as PHASE3
participant "plugin.yaml" as YAML
participant "plugin-unique-deps.json" as REF
participant "宿主 bin/" as BIN
participant "宿主安装清单" as MANIFEST

PU -> PHASE3: 执行原有三层卸载（不变）
PU -> YAML: 读 uniqueDeps
loop 每个 uniqueDep
  PU -> REF: 查询 depName 的引用者列表
  PU -> REF: 从引用者列表移除当前插件
  PU -> MANIFEST: 检查该 DLL 是否是宿主自身依赖
  alt 宿主自身依赖
    PU -> PU: 保留 DLL，跳过删除
  else 非宿主自身依赖
    alt 引用计数归零
      PU -> BIN: 删除 lib{dep}.dll
      PU -> PU: 输出"清理独有依赖 {depName}"
    else 引用计数 > 0
      PU -> PU: 保留 DLL，输出"{depName} 仍被其他插件使用，跳过删除"
    end
  end
end
PU -> REF: 写回更新后的引用计数
@enduml
```

### 5.6.3 异常场景

1. **引用计数文件不存在**
   a. 触发条件：plugin-unique-deps.json 从未创建（v1.0 前的旧版本安装）
   b. 系统行为：跳过独有依赖清理，stderr 输出警告
   c. 用户感知：旧版本升级后可能残留独有依赖 DLL，不影响功能

2. **DLL 被锁定无法删除**
   a. 触发条件：宿主进程仍在使用该 DLL
   b. 系统行为：跳过删除并输出警告，建议用户重启宿主后再清理
   c. 用户感知：卸载成功但提示有残留 DLL

3. **卸载的插件有独有依赖但引用计数不归零**
   a. 触发条件：两个插件共用一个独有依赖，只卸载其中一个
   b. 系统行为：正确保留 DLL，不影响另一个插件
   c. 用户感知：卸载成功，日志提示引用计数状态

---

## 5.7 REQ-LW-007：独有依赖在打包期自动识别与随包

> **v1.3 实现对齐（2026-11-04）**：原表述为"plugingen post-build 钩子"。经核实插件发布由
> `package_release` 统一打包，且打包期天然可获取构建产物与宿主 bin/，故改为**打包期识别**；
> plugingen 只负责在脚手架模板写入 `uniqueDeps: []` 占位。需求本质（不漏库、不多带）不变。

### 5.7.1 业务规则

1. **打包期识别**：每个白名单技能打包时，对比"插件构建产物 DLL 集合"与"宿主 bin/ DLL 集合"。
   a. 验收条件：宿主 bin/ 中已有 → 视为宿主依赖，不随包；宿主 bin/ 中没有 → 视为独有依赖，必须随包

2. **声明优先**：plugin.yaml 的 `uniqueDeps` 为开发者显式声明，优先级最高。
   a. 验收条件：声明且宿主已有 → 不随包；声明且宿主没有 → 从 `libs/{dep}`（含 `@org` 后缀目录）或插件构建目录取源并随包

3. **未声明兜底（fail-safe）**：未声明但确属独有依赖的 DLL 必须自动随包，同时提示补登。
   a. 验收条件：出现该场景 → 日志输出自动随包记录 + 补登提示；不得因未声明而漏库

4. **不改写源码**：打包过程**不得**回写 plugin.yaml（避免打包副作用）。
   a. 验收条件：打包前后 plugin.yaml 内容一致

5. **依赖名称归一化**：包名 → `lib{name}.dll` / `lib{name}.so` / `lib{name}.dylib`（按平台）。
   a. 验收条件：带命名空间的依赖（如 `ystyle::cordis_plugin`）也能正确归一化

6. **找不到源时明确告警**：声明了但 `libs/` 与插件构建目录都没有源文件。
   a. 验收条件：输出告警并指明缺失项，留待人工确认；打包继续，不静默跳过

### 5.7.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "package_release" as PR
participant "plugin.yaml" as YAML
participant "插件构建产物" as BUILD
participant "宿主 bin/" as BIN
participant "libs/" as LIBS
participant "发布包 skills/" as OUT

PR -> YAML: 读 uniqueDeps（可为空）
PR -> BUILD: 列 target/release/bin/*.dll
PR -> BIN: 列宿主依赖 DLL 集合
loop 每个声明依赖
  alt 宿主已有
    PR -> PR: 不随包
  else 宿主没有
    PR -> LIBS: 查 libs/{dep}/.../lib{dep}.*
    LIBS --> PR: 源文件（或空）
    PR -> OUT: 复制到 skills/{name}/target/release/bin/
  end
end
loop 每个未声明但宿主没有的构建产物 DLL
  PR -> OUT: 自动随包（fail-safe）
  PR -> PR: 记录"建议补登 uniqueDeps"
end
@enduml
```

### 5.7.3 异常场景

1. **宿主 bin/ 路径不存在**
   a. 触发条件：开发机未安装 PC 客户端，无宿主 bin/ 目录
   b. 系统行为：宿主依赖集合为空 → 所有构建产物 DLL 都按独有依赖自动随包（宁可多带，不漏库）
   c. 用户感知：日志提示宿主 bin/ 缺失，发布包偏大但可运行

2. **声明的依赖在 libs/ 与构建目录均无源文件**
   a. 触发条件：包名拼写错误 / 依赖未编译
   b. 系统行为：输出缺失告警，跳过该依赖
   c. 用户感知：日志可定位缺失项，人工修正后重打包

3. **旧版 plugin.yaml 无 uniqueDeps**
   a. 触发条件：存量插件未升级清单
   b. 系统行为：声明集合为空，全部走自动识别兜底
   c. 用户感知：无需改造存量插件即可享受瘦身

---

## 5.8 REQ-LW-008：打包后的轻量化校验与离线启动验证

> **v1.3 实现对齐（2026-11-04）**：原设计为"打包脚本内部完成完整离线启动验证"。实际启动宿主需要
> 独立环境与较长时间，因此拆为两层：**① 打包脚本内结构校验（自动、只读、毫秒级）**；
> **② 离线启动验证（发布闸口，按清单人工/CI 执行一次）**。

### 5.8.1 业务规则

1. **打包后结构校验（自动）**：每个技能二进制目录独立复查，只允许"exe + 已登记随包的独有依赖 DLL"。
   a. 验收条件：出现未登记 DLL → 判定校验失败（说明瘦身被其它步骤绕过）

2. **校验结果落日志**：逐技能输出 exe 数、随包独有 DLL 数、二进制体积，并给出汇总与 PASSED/FAILED。
   a. 验收条件：CI 可依据 `[LW-VERIFY] 结果: PASSED/FAILED` 判定

3. **失败策略可配置**：默认告警继续（保护既有发布流程）；显式启用严格模式时中止打包。
   a. 验收条件：严格模式下校验失败 → 不产出可能缺库的包

4. **校验只读**：不得修改发布目录内容。
   a. 验收条件：校验前后目录文件列表一致

5. **离线启动验证（发布闸口）**：发布包解压到干净目录后启动宿主，L3 进程插件与 L2 动态库插件均须加载成功。
   a. 验收条件：按 verification-report.md §5 清单执行，全部满足 = 通过

### 5.8.2 交互流程

```plantuml
@startuml
!theme plain
skinparam shadowing false

participant "package_release" as PR
participant "发布包 skills/" as OUT
participant "日志" as LOG
participant "人工/CI" as CI

PR -> OUT: 技能复制与独有依赖随包完成
PR -> OUT: 逐技能扫描 target/release/bin/
PR -> PR: 比对"已登记随包 DLL"集合
PR -> LOG: 逐技能统计 + 汇总（PASSED/FAILED）
alt FAILED 且启用严格模式
  PR -> LOG: 中止打包
else 其它
  PR -> PR: 继续 SHA256SUMS / tar.gz
end
CI -> CI: 解压到干净目录 → 启动宿主 → 校验插件加载
CI -> LOG: 记录端到端结论
@enduml
```

### 5.8.3 异常场景

1. **技能目录不可读**
   a. 触发条件：权限不足 / 文件被占用
   b. 系统行为：该技能标记校验失败并继续其它技能
   c. 用户感知：日志指出具体技能

2. **校验失败（未登记 DLL）**
   a. 触发条件：其它打包步骤把 DLL 又写回技能目录
   b. 系统行为：默认告警继续；严格模式中止
   c. 用户感知：可据此定位是哪个步骤造成回写

3. **离线启动验证缺少干净环境**
   a. 触发条件：CI 无独立机器 / 无法模拟全新安装
   b. 系统行为：结构校验仍可完成（覆盖大部分风险）；离线启动验证顺延至发布前人工执行
   c. 用户感知：发布闸口清单明确列出待人工确认项

---

# 6. 数据约束

## 6.1 plugin.yaml（schema 扩展）

新增 uniqueDeps 字段，其他字段（name, mode, entry, version 等）**保持原样不变**。

| 字段 | 类型 | 必填 | 约束 |
|------|------|------|------|
| **uniqueDeps** | `List<String>` | 否 | YAML 数组，每个元素是依赖包名（如 `"my_sdk"`）；省略时默认空数组 |

## 6.2 lightweight-manifest.json（v1.3：本期不产出，预留）

> **实现状态**：本期**不生成**该文件。原因：宿主运行期直接从 `plugin.yaml` 读取 `uniqueDeps`，
> 无需额外清单；独立插件 zip 分发属于未来"插件安装器"范畴（见 installer-integration-analysis.md §5）。
> 下表作为未来 schema 的预留定义，避免后续重复设计。

| 字段 | 类型 | 必填 | 约束 |
|------|------|------|------|
| **name** | `String` | 是 | 与 plugin.yaml 的 name 字段一致 |
| **mode** | `String` | 是 | `process` 或 `sync` |
| **binary** | `String` | 是 | 发布包中二进制文件名（如 `"skill_codelabs.exe"`） |
| **runtimeDeps** | `List<String>` | 是 | 运行时依赖列表（宿主 bin/ 中已有的 DLL 名） |
| **uniqueDeps** | `List<String>` | 是 | 独有依赖列表（宿主 bin/ 中没有，需要安装期复制） |
| **schemaVersion** | `Int` | 是 | 固定值 `1`，便于未来 schema 演进 |

## 6.3 plugin-unique-deps.json

引用计数文件，位于宿主 bin/ 同级目录（`<runtime-home>/plugin-unique-deps.json`）。

| 字段 | 类型 | 必填 | 约束 |
|------|------|------|------|
| **depRefs** | `Object` | 是 | key = depName，value = 使用该 dep 的插件名数组 |
| **schemaVersion** | `Int` | 是 | 固定值 `1` |

> **v1.3 实现对齐**：宿主自身 DLL 保护不写入该文件，改为读取 installer 产出的
> `pc-install-manifest.json` 判定（`LightweightDepHelper.isDepInHostManifest`，
> 卸载侧 `pluginuninstall.isDepInHostManifestPlugin`）。因此原 `depsInManifest` 字段**取消**。

**示例**：
```json
{
  "depRefs": {
    "my_custom_sdk": ["skill_a", "skill_b"],
    "special_util": ["skill_a"]
  },
  "schemaVersion": 1
}
```

## 6.4 宿主 bin/ 路径推导

统一路径推导逻辑：

| 约束 | 说明 |
|------|------|
| **推导源** | `Path.dirname(args[0])` 或 `std.env.executablePath()` 拿到 agentskills-runtime.exe 所在目录 |
| **拼接规则** | `{exeDir}/runtime/{platform}/release/bin/` |
| **跨平台** | platform = `win-x64` / `linux-x64` / `macos-arm64`（与安装器一致） |
| **缓存** | 宿主启动时推导一次，缓存到静态变量，不再重复计算 |

## 6.5 cjpm.toml 不新增字段

**硬约束**：轻量化方案不要求 cjpm.toml 新增任何字段。开发者继续声明完整依赖（与现状一致），轻量化发生在发布包裁剪和运行时路径配置环节。

---

# 附录 A：八个需求项汇总

| 需求 ID | 需求标题 | 涉及模块 | Spike 依赖 |
|---------|---------|---------|-----------|
| REQ-LW-001 | L3 进程轨 DLL 搜索路径桥接 | CordisHostManager | ✅ Spike-1 已验证（PATH 设置 PASS） |
| REQ-LW-002 | L2 动态库轨 DLL 搜索路径配置 | PluginDylibLoader | ✅ Spike-1 已验证（SetDllDirectory PASS） |
| REQ-LW-003 | 发布包轻量化裁剪 | package_release | 待 REQ-LW-001/002 实现后验证 |
| REQ-LW-004 | plugin.yaml 新增 uniqueDeps 字段 | plugingen / plugin.yaml schema | 无 Spike 依赖 |
| REQ-LW-005 | 独有依赖安装期自动处理 | CordisHostManager（增强） | 无 Spike 依赖 |
| REQ-LW-006 | pluginuninstall 对称清理独有依赖 | pluginuninstall | 无 Spike 依赖 |
| REQ-LW-007 | 独有依赖在打包期自动识别与随包 | package_release（+plugingen 模板占位） | 无 Spike 依赖 |
| REQ-LW-008 | 打包后轻量化校验 + 离线启动验证 | package_release（增强） | 待 REQ-LW-003 实现后验证 |

# 附录 B：实施顺序建议

```
第一阶段（宿主侧增强）:
  REQ-LW-002 → REQ-LW-001    // L2 SetDllDirectory 先做，L3 PATH 后做
  REQ-LW-004                 // plugin.yaml schema 扩展，无依赖
  REQ-LW-005                 // 独有依赖安装期处理（依赖 004）

第二阶段（工具链增强）:
  REQ-LW-007                 // plugingen post-build（依赖 004）
  REQ-LW-003                 // package_release 裁剪（依赖 004, 007）
  REQ-LW-008                 // 验证自动化（依赖 003）

第三阶段（卸载增强）:
  REQ-LW-006                 // pluginuninstall 清理（依赖 005）
```

# 附录 C：不做清单（Out of Scope）

- ❌ L1 内嵌轨轻量化（与宿主编译期绑定）
- ❌ WASM 沙箱插件（独立技术路线）
- ❌ 仓颉 cjpm 编译器改造（硬约束）
- ❌ 硬链接 / 符号链接机制（v1.0 用复制，后续评估）
- ❌ Windows 以外的平台深度适配（v1.0 Windows 优先，跨平台在 design 步细化）
- ❌ 插件市场（与轻量化无关）

---

**文档结束 — 等待 gate-spec 闸口决策**
