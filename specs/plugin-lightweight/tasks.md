# tasks.md —— 插件轻量化方案任务规划

> **工程 ID**: plugin-lightweight
> **关联需求**: [spec.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/spec.md)
> **关联设计**: [design.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/design.md)
> **生成日期**: 2026-11-03
> **版本**: v1.3.1（2026-11-04 文档一致性自查：T-07/T-08/T-09 任务段按最终实现重写；T-12 仅剩人工运行期验证）
> **状态**: Active — 11/12 已完成，1 项待人工端到端执行
> **前置文档**: research.md ✅、spec.md ✅、design.md ✅、SPIKE-1-RESULT.md ✅、installer-integration-analysis.md ✅、package_release-adaptation-analysis.md ✅、**verification-report.md ✅（新增）**

---

## 开发规范（全任务强制遵守）

- **语言与工具绑定**：本工程全部宿主侧仓颉代码 → **cangjie-coder** 技能；脚本增强（package_release）→ Shell/PowerShell
- **二次开发底座优先**：宿主侧改动严格遵循 `uctoo-dev-manual` + `docs/uctoo-v4/*.md`；本工程无新建表/列（轻量化是运行时路径配置，不涉及 DB schema 变更）
- **编译约束**：**严禁运行 cjpm build**；编译由人工在独立 cmd 环境执行并回传结果
- **仓颉代码必须使用 cangjie-coder 技能**：遵循四步工作流（查阅 CangjieSkills → 检索代码片段 → 编辑适配 → 写入文件）
- **复用原则**：design.md §8.3 明确"不改动文件"清单，改动范围严格限 design.md §8.2 "修改文件"清单
- **日志规范**：宿主侧日志统一用 `magic.log.LogUtils`，前缀 `[LightweightDepHelper]` / `[CordisHostManager]` / `[PluginDylibLoader]`
- **错误处理**：所有跨平台路径推导、独有依赖复制、PATH 设置都有 try/catch，失败时记录 stderr 并返回明确错误（不静默跳过）

---

## 任务总览

| 编号 | 任务 | 关联需求 | 关联设计 | 优先级 | 状态 | 产出物 |
|------|------|---------|---------|--------|------|--------|
| T-01 | 新建 LightweightDepHelper 助手类（宿主 bin 推导 + 跨平台抽象） | REQ-LW-001/002/005/006 | §3.1 | **P0** | ✅ 已完成 | `src/plugin/lightweight_dep_helper.cj` |
| T-02 | PluginManifestEntry schema 扩展（uniqueDeps 字段） | REQ-LW-004 | §3.4 | **P0** | ✅ 已完成 | plugin.yaml 解析类增量修改 |
| T-03 | PluginDylibLoader 增强（initializeDllSearch + SetDllDirectory） | REQ-LW-002 | §3.3 | **P0** | ✅ 已完成 | `plugin_dylib_loader.cj` 增量修改 |
| T-04 | CordisHostManager 增强（PATH 设置 + 独有依赖准备 + prepareLightweightFor） | REQ-LW-001/005 | §3.2 | **P0** | ✅ 已完成 | `cordis_host_manager.cj` 增量修改 |
| T-05 | 宿主安装清单解析（isDepInHostManifest 实现） | REQ-LW-006 | §3.1.6 | **P1** | ✅ 已完成 | LightweightDepHelper 内置方法 |
| T-06 | 引用计数文件读写（plugin-unique-deps.json） | REQ-LW-005/006 | §3.1.5 | **P1** | ✅ 已完成 | LightweightDepHelper + RefCountFile 内置 |
| T-07 | uniqueDeps 声明 + package_release 打包时自动识别（含 plugingen 模板占位） | REQ-LW-007 | §3.5 | **P1** | ✅ 已完成 | `package_release/main.cj`（handleUniqueDepsForSkill）、`PluginGenerator.cj`、`CrudPluginGenerator.cj` |
| T-08 | package_release 轻量化适配（规则 1.5 排除 DLL + 独有依赖随包） | REQ-LW-003 | §3.6 | **P1** | ✅ 已完成 | `src/scripts/package_release/main.cj`（isExcludedBy + runSkillCopyStep） |
| T-09 | 瘦身校验（打包后 runLightweightVerifyStep + --strict-lw） | REQ-LW-008 | §3.6.3 | **P2** | ✅ 已完成 | `package_release/main.cj`；实测见 verification-report.md |
| T-10 | pluginuninstall 第四层增强（独有依赖清理 + 引用计数） | REQ-LW-006 | §3.7 | **P1** | ✅ 已完成 | `pluginuninstall.cj` 增量修改 |
| T-11 | 宿主 main 入口串联（initializeDllSearch 调用时机） | REQ-LW-002 | §3.3.3 | **P0** | ✅ 已完成 | 宿主 main.cj 入口增量 |
| T-12 | 端到端集成验证（发布包解压到干净目录 → 宿主启动 → L3/L2 插件加载） | 全量 | design 全文 | **P1** | ⏳ 待人工执行 | 步骤与判据见 [verification-report.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/verification-report.md)（自动部分已 PASS，运行期需人工跑一次） |

> **落点修正说明（v1.1→v1.3 演进）**：
> - v1.1 曾设想新建 `detect_unique_deps` / `package_plugin` 两个独立工具；
> - v1.2 源码深读后确认插件打包已由 `src/scripts/package_release/main.cj` 承担（PS-T029 只拷 exe、PS-LRT-01 拷资源、PS-SKILLS 整目录复制），因此取消新建工具；
> - v1.3 最终落地：`isExcludedBy` 加规则 1.5 排除宿主依赖 DLL，`runSkillCopyStep` 增加独有依赖"声明优先 + 自动识别兜底"随包逻辑与打包后校验（`--strict-lw` 可中止），plugingen 两个脚手架模板写入 `uniqueDeps: []` 占位。
> - **与 installer（ucInstaller.exe）零关联**：installer 只管宿主安装，不涉及插件生命周期。详见 [installer-integration-analysis.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/plugin-lightweight/installer-integration-analysis.md)。

---

## 任务依赖关系图

```
T-01 (LightweightDepHelper 基础类)
  ├─→ T-03 (PluginDylibLoader SetDllDirectory) ──→ T-11 (宿主入口串联)
  ├─→ T-04 (CordisHostManager PATH + 独有依赖)
  ├─→ T-05 (宿主安装清单解析) ──→ T-06 (引用计数文件) ──→ T-10 (pluginuninstall)
  ├─→ T-07 (独有依赖识别：打包期识别 + 脚手架模板占位)
  └─→ T-08 (package_release 瘦身适配) ──→ T-09 (打包后轻量化校验)
       ↑
T-02 (plugin.yaml schema 扩展) ─────┘

T-12 (端到端集成验证) ← T-03 + T-04 + T-08 + T-10 全部完成后
```

**可并行组**（依赖解耦后）：
```
并行组 1: T-03 ← T-01 完成 后 与 T-04 并行（二者都依赖 T-01 但互不依赖）
并行组 2: T-05 + T-07（都依赖 T-01 但互不依赖）
并行组 3: T-08 + T-10（T-08 与 T-07 为同一次 package_release 改动，T-10 依赖 T-06）
```

---

## 任务详细说明

### T-01 LightweightDepHelper 基础类

- **目标**：design §3.1 全部。创建跨平台轻量依赖助手类，集中处理宿主 bin 推导、跨平台 PATH 构建、SetDllDirectory/等价 API、独有依赖就绪检查。
- **输入**：无（新建类，无前置依赖）
- **步骤**：
  1. 确定平台识别方式（`std.env.executablePath()` 所在目录名含 `win-x64` / `linux-x64` / `macos-arm64`）
  2. 实现 `getHostBinPath()` —— 从 exe 所在目录推导并缓存
  3. 实现 `buildChildProcessPath(origPath)` —— 跨平台 PATH 拼接
  4. 实现 `setDllSearchDir(hostBinPath)` —— Windows 调 kernel32 SetDllDirectoryW（FFI），Linux/macOS 设环境变量
  5. 实现 `ensureUniqueDepsReady(deps)` —— 逐个检查宿主 bin/ 是否存在，缺失则从开发环境 libs/ 复制
  6. 实现 `resolveDepDllName(depName)` —— 跨平台 dll 文件名归一化
  7. 定义异常类 `LwConfigException` / `LwDepMissingException`（在 helper 内或公共位置）
- **产出物**：`src/plugin/lightweight_dep_helper.cj`（新文件，仓颉代码）
- **验收**：
  - [ ] `getHostBinPath()` 返回的路径指向实际包含 280+ DLL 的目录
  - [ ] Windows 上 `setDllSearchDir(hostBinPath)` 返回 true
  - [ ] `ensureUniqueDepsReady(["json4cj"])` 发现宿主 bin/ 已有 libjson4cj.dll → 跳过复制
  - [ ] `resolveDepDllName("my_sdk")` 在 Windows 上返回 `"libmy_sdk.dll"`
  - [ ] 仓颉编译通过（人工确认）
- **风险**：
  - Windows 上 SetDllDirectoryW 的 FFI 调用需要正确处理 WCHAR* 参数和返回值（Spike-1 已验证 .NET 侧可行，仓颉 FFI 需注意）
  - 宿主 bin 路径推导依赖 PC 客户端安装目录结构不变（design §4.2.1 确认 exe dir == bin dir）

### T-02 PluginManifestEntry schema 扩展

- **目标**：design §3.4。为 plugin.yaml 解析类新增 `uniqueDeps` 可选字段。
- **输入**：无（独立增量）
- **步骤**：
  1. 定位 plugin.yaml 解析类（`PluginManifestEntry` 或同等职责类）
  2. 新增字段 `public var uniqueDeps: ?ArrayList<String> = None`
  3. 确认 yaml4cj 能正确映射 `uniqueDeps` 数组（缺失 → None，空 → Some([])，有值 → Some([...])）
  4. 在宿主已有 plugin.yaml 上做兼容性测试（缺失 uniqueDeps → 字段为 None，不影响现有逻辑）
- **产出物**：plugin.yaml 解析类（具体文件路径待 code 步 search 确认）
- **验收**：
  - [ ] codelabs plugin.yaml（无 uniqueDeps）→ 解析后 uniqueDeps = None
  - [ ] 手动给某个 plugin.yaml 加 `uniqueDeps: [my_sdk]` → 解析后 uniqueDeps = Some(["my_sdk"])
  - [ ] 仓颉编译通过（人工确认）

### T-03 PluginDylibLoader 增强（SetDllDirectory）

- **目标**：design §3.3。L2 动态库轨的 DLL 搜索路径配置。
- **输入**：T-01（依赖 LightweightDepHelper）
- **步骤**：
  1. 新增 import `magic.plugin.LightweightDepHelper`
  2. init() 中新增 `private let lwHelper: LightweightDepHelper` 字段
  3. 新增 `initializeDllSearch(): Unit` 方法，内部调 `lwHelper.setDllSearchDir(hostBinPath)` + 日志输出
  4. `loadFromDylib()` catch 块增强：日志中输出 "DLL 搜索目录已设置 = xxx" 诊断信息
- **产出物**：`src/plugin/plugin_dylib_loader.cj`（增量修改 ~20 行）
- **验收**：
  - [ ] 调 `initializeDllSearch()` 后，宿主进程内 DLL 搜索顺序已包含宿主 bin/
  - [ ] PackageInfo.load 加载插件动态库时，能从宿主 bin/ 找到 fountain 等依赖 DLL（不出现 "无法找到仓颉动态库模块文件"）
  - [ ] 仓颉编译通过（人工确认）

### T-04 CordisHostManager 增强（PATH + 独有依赖）

- **目标**：design §3.2。L3 进程轨 PATH 设置桥接 + prepareLightweightFor 独有依赖准备。
- **输入**：T-01（依赖 LightweightDepHelper）、T-02（依赖 uniqueDeps 字段）
- **步骤**：
  1. 新增 import `magic.plugin.LightweightDepHelper`
  2. init() 中新增 `private let lwHelper: LightweightDepHelper` 字段
  3. 新增 `private func prepareLightweightFor(entry: PluginManifestEntry): Bool` —— 调 lwHelper.ensureUniqueDepsReady(entry.uniqueDeps)，失败返回 false 并写日志
  4. 增强 `toCordisEntry()` —— 构造 cordis PluginEntry 后调 `lwHelper.buildChildProcessPath(origPath)`，设置 `cordisEntry.setEnv("PATH", newPath)`
  5. 增强 `loadProcessPlugins()` —— for 循环中每个 process 插件先调 `prepareLightweightFor()`，失败则 result.failed + continue
- **产出物**：`src/plugin/cordis_host_manager.cj`（增量修改 ~30 行）
- **验收**：
  - [ ] codelabs 插件启动时，子进程 PATH 最前是宿主 bin/（可通过子进程 echo $PATH 验证）
  - [ ] 独有依赖缺失时，prepareLightweightFor 返回 false，result.failed 中包含插件名和失败原因
  - [ ] PATH 设置后 cordisHost.launchPlugin 能正常拉起插件
  - [ ] 仓颉编译通过（人工确认）

### T-05 宿主安装清单解析

- **目标**：design §3.1.6。实现 `isDepInHostManifest(depName)` —— 从宿主自身安装清单 DLL 名中做存在性判断。
- **输入**：T-01（依赖 LightweightDepHelper 已创建）
- **步骤**：
  1. 确定宿主安装清单 JSON 的位置（`{hostBin}/../pc-install-manifest.json`，需确认 PC 客户端实际产物）
  2. 在 LightweightDepHelper 中新增 `isDepInHostManifest(depName: String): Bool` 方法
  3. 首次调用时缓存 manifest 内容到静态变量，后续直接查缓存
  4. manifest 文件不存在时保守处理：返回 false（不保护 → 避免误删）+ stderr 警告
- **产出物**：LightweightDepHelper 增量 ~20 行
- **验收**：
  - [ ] `isDepInHostManifest("plugin_spi")` → true（宿主自带）
  - [ ] `isDepInHostManifest("my_custom_sdk")` → false（独有）
  - [ ] manifest 文件不存在时返回 false + 警告（不崩溃）

### T-06 引用计数文件读写

- **目标**：design §3.1.5 + spec §6.3。`plugin-unique-deps.json` 的增/减/读写。
- **输入**：T-01 + T-05（依赖清单保护判断）
- **步骤**：
  1. 定义引用计数文件路径：`{hostBin}/../plugin-unique-deps.json`
  2. LightweightDepHelper 中新增：
     - `loadRefCount(): RefCountFile` —— 读 JSON，文件不存在返回空结构
     - `saveRefCount(file: RefCountFile): Unit` —— 写 JSON（pretty print）
     - `incRefCount(depName: String, pluginName: String): Unit` —— 追加到 depRefs[depName]
     - `decRefCount(depName: String, pluginName: String): Bool` —— 从数组移除，返回数组新长度（判断是否归零）
  3. 并发安全：所有读写加互斥锁（宿主进程内单插件启动基本串行，但防万一）
- **产出物**：LightweightDepHelper 增量 ~60 行
- **验收**：
  - [ ] 首次调用 loadRefCount 时文件不存在 → 返回空 RefCountFile + 创建初始文件
  - [ ] incRefCount + decRefCount 对同一 depName 操作后数组长度正确
  - [ ] decRefCount 当数组只剩当前插件名时 → remove → 返回 0
  - [ ] JSON 文件格式符合 spec §6.3 schema

### T-07 独有依赖识别与随包（plugin.yaml uniqueDeps + package_release 兜底）

- **目标**：design §3.5。打包期识别「宿主 bin/ 不提供的独有依赖」，声明优先、自动兜底随包；不引入独立 `--post-build` 钩子，也不回写 plugin.yaml。
- **输入**：T-02（uniqueDeps 字段定义）
- **步骤**：
  1. plugingen 两套模板（`PluginGenerator.cj` / `CrudPluginGenerator.cj`）在 plugin.yaml 的 header（保护区外）输出 `uniqueDeps: []` 占位与 TODO 注释，重新生成不会覆盖
  2. package_release 在复制完技能产物后逐技能调用 `handleUniqueDepsForSkill`：
     - 读 plugin.yaml `uniqueDeps`（`readUniqueDepsFromPluginYamlSimple`，跨行/单行列表均可）
     - 与宿主 `bin/` 实际 DLL 集合、插件构建产物 DLL 集合比对
     - ① 已声明且宿主有 → `[LW-OK]`（不随包）
     - ② 已声明且宿主无 → `findUniqueDepSource` 定位 `libs/<dep>` 或 `<dep>@org` 的构建产物 → `shipDllToPluginRelease` → `[LW-COPY]`
     - ③ 未声明且宿主无（且出现在插件构建产物里）→ 自动随包 `[LW-AUTO]` + `[LW-HINT]` 提示补登
     - ④ 声明了但找不到源 → `[LW-MISS]` 告警（不中止）
  3. 已随包 DLL 集合回传给 T-09 校验步骤，作为白名单
- **产出物**：`src/scripts/package_release/main.cj` 增量（`handleUniqueDepsForSkill` + `collectHostProvidedDlls` + 3 个 helper）+ 两个生成器模板各 1 行
- **验收**：
  - [ ] 旧 plugin.yaml（无 `uniqueDeps` 字段）→ 走第三条兜底路径，打包不报错（向后兼容）
  - [ ] 声明项宿主已有 → 只打印 `[LW-OK]`，不复制
  - [ ] 声明项宿主没有且找得到源 → 复制到 `target/release/bin/skills/{name}/` 与 `skills/{name}/target/release/bin/` 两处，打印 `[LW-COPY]`
  - [ ] 打包过程不修改 plugin.yaml（只读）
  - [ ] 仓颉编译通过（人工确认）

### T-08 package_release 轻量化适配（规则 1.5）

- **目标**：design §3.6。在既有 `runSkillCopyStep` 内做裁剪，不新增 `--lightweight` 开关（默认即为瘦身发布路径），不改动 PS-T029 / PS-LRT-01 / SHA256SUMS / tar.gz。
- **输入**：T-02（uniqueDeps 字段）、T-07（识别与随包逻辑）
- **步骤**：
  1. `isExcludedBy` 新增规则 1.5：`target/release/bin/` 下的 `.dll` / `.so` / `.dylib` 一律排除
  2. `runSkillCopyStep(rootPath, strictLw)` 按技能整目录复制时天然只留下 exe 与资源
  3. 复制后逐技能调用 T-07 的 `handleUniqueDepsForSkill`，把独有依赖补进该技能目录
  4. 不产出 `lightweight-manifest.json`（见 spec §6.2「本期不产出」），依赖清单一律读宿主 `pc-install-manifest.json`
- **产出物**：`src/scripts/package_release/main.cj` 增量（规则 1.5 + 签名改造 + 调用点）
- **验收**：
  - [ ] staging 的 `target/release/bin/skills` 下 DLL 数量 = 0
  - [ ] 各技能 exe 仍在（6 个 L3 插件 exe 完整）
  - [ ] 宿主 bin/ 的宿主 DLL 复制（cordis-cj 等）不受影响，`Total DLLs copied` 与裁剪前同量级
  - [ ] SHA256SUMS 条目数与 tar.gz 正常产出

### T-09 打包后轻量化校验（runLightweightVerifyStep + --strict-lw）

- **目标**：spec REQ-LW-008。打包末尾在 staging 目录内做静态校验（不启动宿主、不加载 DLL），失败按开关决定是否中止。
- **输入**：T-08（裁剪后的 staging 目录）、T-07（随包白名单 `shippedDeps`）
- **步骤**：
  1. 新增 `--strict-lw` 参数（默认 false：只报告；为 true 时校验失败即中止打包）
  2. `runLightweightVerifyStep` 逐技能统计：exe 数量、随包 DLL 数量、目录体积
  3. 未在 T-07 白名单中登记的 DLL → `[LW-VERIFY-FAIL]` 逐条列出
  4. 输出 `[LW-VERIFY] 汇总` 与 `结果: PASSED / FAILED`
  5. 校验只读 staging 目录，不创建临时目录、不清理任何产物
- **产出物**：`src/scripts/package_release/main.cj` 增量（`runLightweightVerifyStep` + `formatBytes`）
- **验收**：
  - [ ] 校验通过 → 日志出现 `[LW-VERIFY] 汇总` 与 `结果: PASSED`，打包继续
  - [ ] 校验失败且未加 `--strict-lw` → 打印 FAILED，打包仍完成
  - [ ] 校验失败且加 `--strict-lw` → 中止打包并返回非 0
  - [ ] 校验步骤不修改 staging、不影响 SHA256SUMS 与 tar.gz 生成

### T-10 pluginuninstall 第四层独有依赖清理

- **目标**：design §3.7。卸载工具新增第四层清理（带引用计数 + 宿主自身 DLL 保护）。
- **输入**：T-05 + T-06（依赖清单保护 + 引用计数机制）
- **步骤**：
  1. 定位 pluginuninstall CLI 工具文件（`src/plugin/tools/pluginuninstall/pluginuninstall.cj`）
  2. 在现有三层卸载逻辑后（或与 --purge 配合）新增第四层
  3. 读 LightweightDepHelper（import + 实例化）
  4. 读 plugin.yaml uniqueDeps
  5. 对每个 depName：
     - isDepInHostManifest → true → 跳过（宿主自身 DLL 保护）
     - decRefCount → 返回数组新长度
     - 数组为空 → 删除宿主 bin/ 下对应 DLL（File.remove）
     - 数组非空 → 输出 "仍被 N 个插件使用，跳过删除"
  6. 写回更新后的 plugin-unique-deps.json
- **产出物**：`src/plugin/tools/pluginuninstall/pluginuninstall.cj` 增量 ~50 行
- **验收**：
  - [ ] A、B 两插件共用 depX → 卸载 A → depX 保留（引用计数从 2 变 1）
  - [ ] 再卸载 B → depX 被删除（引用计数归零）
  - [ ] 卸载任一插件不会删除 plugin_spi.dll（宿主自身 DLL）
  - [ ] DLL 被占用无法删除 → 输出警告，不崩溃
  - [ ] 仓颉编译通过（人工确认）

### T-11 宿主入口串联

- **目标**：design §3.3.3。确保 PluginDylibLoader.initializeDllSearch() 在正确时机被调用（宿主启动早期、首次 PackageInfo.load 之前）。
- **输入**：T-03（PluginDylibLoader 已有 initializeDllSearch 方法）
- **步骤**：
  1. 定位宿主 main() / app.run() 入口文件（需 search 确认）
  2. 在 PluginHostManager 构造完成后、首次加载任何 sync/dylib 插件之前，插一行：
     `pluginHostManager.dylibLoader.initializeDllSearch()`
  3. 加 try/catch 包一层，SetDllDirectory 失败不应该阻断宿主整体启动
  4. 确认 PluginHostManager 内部能拿到 PluginDylibLoader 实例（可能需要暴露 getter）
- **产出物**：宿主入口文件增量 ~5 行 + PluginHostManager 可能的 getter 增量
- **验收**：
  - [ ] 宿主启动日志中有一条 "[PluginDylibLoader] DLL 搜索目录已设置"
  - [ ] 这条日志出现在任何 "[PluginDylibLoader] loading dylib" 日志之前
  - [ ] SetDllDirectory 返回 false 时宿主继续启动（只警告不终止）
  - [ ] 仓颉编译通过（人工确认）

### T-12 端到端集成验证

- **目标**：整体验证。综合 Spike-2（L2 轨 PackageInfo.load 自动受益 SetDllDirectory）+ Spike-3（极简发布包端到端启动）升级版。
- **输入**：T-03 + T-04 + T-08 + T-10 全部完成后
- **步骤**：
  1. **L3 轨 PATH 验证**：宿主启动后 codelabs 插件子进程 echo PATH，确认宿主 bin/ 在最前
  2. **L3 轨 DLL 加载验证**：codelabs 插件启动成功（cordis_handshake active），不出现 "无法加载依赖 DLL"
  3. **L2 轨 SetDllDirectory 验证**：如果有 L2 轨插件（如 entity），验证其 PackageInfo.load 能自动从宿主 bin/ 找 fountain DLL
  4. **极简发布包离线安装**：用 `package_release`（默认即瘦身路径）打一个包 → 手动解压到全新 PC 客户端安装目录 → 宿主启动 → 插件正常运行
  5. **独有依赖生命周期**：A 插件声明独有 depX → 安装时 depX 复制到宿主 bin/ → 安装 B 插件也声明 depX → 引用计数从 1 变 2 → 卸载 A → depX 保留（计数 1） → 卸载 B → depX 删除
  6. **pluginuninstall 宿主 DLL 保护**：卸载任一插件不删除 plugin_spi.dll / libcangjie-runtime.dll
  7. **向后兼容**：旧版携带完整依赖 DLL 的插件发布包继续能被宿主加载
- **产出物**：验证报告（Markdown），可附在本目录或 test-report.md
- **验收**：以上 7 项全部通过
- **风险**：第 4 项需要全新 PC 客户端安装目录，在开发机上做可能覆盖已有安装——建议在临时目录或虚拟机中执行

---

## 需求覆盖追踪矩阵

| spec 需求 | 对应任务 | 覆盖状态 | 备注 |
|-----------|---------|---------|------|
| REQ-LW-001（L3 PATH 桥接） | T-01 + T-04 | ✅ 全覆盖 | prepareLightweightFor + toCordisEntry PATH 设置 |
| REQ-LW-002（L2 SetDllDirectory） | T-01 + T-03 + T-11 | ✅ 全覆盖 | initializeDllSearch + 宿主入口串联 |
| REQ-LW-003（发布包裁剪） | T-08 | ✅ 全覆盖 | 规则 1.5 排除 DLL，默认打包即瘦身 |
| REQ-LW-004（uniqueDeps schema） | T-02 + T-07 | ✅ 全覆盖 | PluginManifestEntry 增量 + 模板占位 |
| REQ-LW-005（独有依赖安装期处理） | T-01 + T-04 + T-06 | ✅ 全覆盖 | ensureUniqueDepsReady + 引用计数写入 |
| REQ-LW-006（pluginuninstall 清理） | T-05 + T-06 + T-10 | ✅ 全覆盖 | 清单保护 + 引用计数 + 第四层 |
| REQ-LW-007（独有依赖打包期识别） | T-07 | ✅ 全覆盖 | 声明优先 + [LW-AUTO] 兜底随包，不回写 plugin.yaml |
| REQ-LW-008（打包后校验） | T-09 + T-12 | ✅ 全覆盖 | runLightweightVerifyStep + --strict-lw + 端到端集成 |
| DFX 性能约束 | T-11 | ✅ 部分覆盖 | 启动额外耗时 < 10ms 由 Spike-1 间接证明，端到端再验 |
| DFX 可靠性约束 | T-01 + T-06 | ✅ 全覆盖 | PATH 显式传递 + 引用计数文件保护 |
| DFX 安全性约束 | T-03 + T-04 | ✅ 全覆盖 | SetDllDirectory 安全缓解（宿主入口加 SetDllDirectoryW("")） |
| DFX 兼容性约束 | T-02 + T-03 + T-04 | ✅ 全覆盖 | uniqueDeps 缺失 → None 跳过；旧版发布包继续能加载 |
| 不做事项（Out of Scope） | 无 | N/A | L1 内嵌轨、WASM、cjpm 编译器、硬链接/符号链接（v1.0） |

---

## 验收检查清单（终验）

- [ ] REQ-LW-001 ~ REQ-LW-008 八条需求全部有对应实现并通过其验收条件
- [ ] 宿主 bin 路径推导正确（280+ DLL 都在目录中）
- [ ] L3 轨 PATH 设置后子进程能加载所有依赖 DLL（cordis_handshake active）
- [ ] L2 轨 SetDllDirectory 后 PackageInfo.load 能加载 fountain 依赖
- [ ] 独有依赖生命周期闭环：安装 → 引用计数+1 → 卸载 → 引用计数-1 → 归零删除
- [ ] 卸载时宿主自身 DLL（plugin_spi / cangjie-runtime / fountain）被保护
- [ ] 极简发布包只有二进制，无任何依赖 DLL（规则 1.5 生效，staging DLL=0）
- [x] lightweight-manifest.json —— 本期不产出（已移出范围，预留字段见 spec §6.2）
- [ ] 打包末尾输出 `[LW-VERIFY] 汇总` 且结果为 PASSED
- [ ] plugin-unique-deps.json schemaVersion = 1 且引用计数正确
- [ ] 旧版携带完整依赖 DLL 的发布包继续能加载（向后兼容）
- [ ] DFX 安全性约束：SetDllDirectoryW("") 调用在宿主启动早期执行
- [ ] DFX 可靠性约束：PATH 显式传递通过 ProcessStartInfo.EnvironmentVariables
- [ ] 编译 / 类型检查 / lint 通过（人工确认）
- [ ] spec / design / tasks 三份文档与最终实现一致（无漂移）

---

## 修订记录 / 多轮迭代

| 日期 | 轮次 | 触发来源 | 改动 | 验证结果 |
|------|------|---------|------|---------|
| 2026-11-03 | v1.0 | gate-design 确认 | 初始版本，12 条任务全量拆解 | 自检通过，等待 gate-task 闸口 |
| 2026-11-04 | v1.1 | 代码实现后核实 installer 架构 | ① 新增 installer-integration-analysis.md 证明 installer 零插件关联；② T-07/T-08 落点修正为 runtime 插件工具域（新建 detect_unique_deps + package_plugin）；③ 第一阶段 8 个任务标记为已完成 | 宿主侧编译通过 ✅，pluginuninstall T-10 增量完成 |
| 2026-11-04 | v1.2 | package_release 源码深读（1850 行） + release-skills.json | ① 新增 package_release-adaptation-analysis.md 揭示完整技能打包 4 步链路；② **T-08 定位彻底修正**——无需新建独立 package_plugin，改现有 package_release 的 isExcludedBy + runSkillCopyStep 即可；③ **T-07 简化**——不单独建 detect_unique_deps 工具，手工写 uniqueDeps + package_release 内校验即可；④ 改动范围从"新建 2 个工具"收缩到"修改 1 个现有脚本"（净减 5 行） | 代码路径确认清晰：PS-T029 本就只拷 exe，PS-SKILLS 的 isExcludedBy 规则 1.5 加 DLL 排除，runSkillCopyStep 加清单式收集 + 独有依赖处理 |
| 2026-11-04 | v1.3 | 打包实测日志 release-log.txt + release-old/new.png 复核 | ① T-07 落地：`handleUniqueDepsForSkill`（声明优先 + 自动识别兜底 fail-safe）+ plugingen 两个模板写 `uniqueDeps: []`；② T-09 落地：`runLightweightVerifyStep` 打包后独立校验 + `--strict-lw` 严格模式；③ 新增 verification-report.md 记录实测数据；④ design.md §3.5/§3.6 按实际实现重写 | 实测：tar.gz 675,818 KB → 495,923 KB（-179,895 KB / -26.6%）；发布目录 `skills/*/target/release/bin/` 仅剩 exe，零宿主依赖 DLL ✅ |
| 2026-11-04 | v1.3.1 | 文档一致性自查 | ① T-07/T-08/T-09 详细任务段按最终实现重写（移除已废弃的 `--post-build` / `--lightweight` / `lightweight-manifest` / `--skip-verify` 表述）；② T-12 步骤 4 改回默认打包命令；③ 需求覆盖矩阵同步 | 无代码改动，文档零漂移 |

---

**tasks.md 结束 — 11/12 已完成，T-12 待人工端到端执行**
