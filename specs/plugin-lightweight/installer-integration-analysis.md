# 插件轻量化 —— installer 关联分析

**版本**：v1.2（2026-11-04 修订：文件已存在插件打包逻辑，取消"新建工具"结论）  
**日期**：2026-11-04  
**触发原因**：用户提出"插件打包发布在 installer 中实现"，需核实 installer 是否涉及插件链路，以决定轻量化方案是否需要 installer 侧改动。

---

## 1. 结论先行

> **installer（ucInstaller.exe）当前完全不涉及插件生命周期**，轻量化方案**不需要 installer 侧任何改动**。
> 插件打包逻辑**已存在**于 `src/scripts/package_release/main.cj`（PS-T029 / PS-LRT-01 / PS-SKILLS 三步），
> 轻量化只需在该脚本上加"排除 DLL + 独有依赖随包 + 打包后校验"，**无需新建任何工具**。
> installer 与该方案的唯一关联是：它在宿主安装时产出 `pc-install-manifest.json`，被轻量化的
> "宿主自身 DLL 保护"判断读取——但 installer 无需感知引用计数。

---

## 2. 三方代码路径实证

### 2.1 installer（ucInstaller.exe）—— 只管宿主

| 能力 | 文件 | 职责 | 涉及插件？ |
|------|------|------|-----------|
| 环境检查 | `installer/src/services/envcheck.cj` | PostgreSQL / VC++ 运行时 / 磁盘空间 | ❌ |
| 编排器 | `installer/src/core/orchestrator.cj` | S0~S8 八步安装流程（initdb → deploy → envfile → bcrypt_admin → seed import） | ❌ |
| release 管理 | `installer/src/core/relmgr.cj` | staging / snapshotExisting / verifyReleaseAt | ❌ |
| devkit（开发套件） | `installer/src/services/devkit/{install,init,registry,verify}.cj` | DK-1~DK-8 组件（其中 DK-3 = git clone runtime 源码） | ❌ |
| seed 导入 | `installer/src/services/seed/{importer,rbac,verify}.cj` | `seed apply --file *.json` | ❌ |
| HTTP 运维端点 | `installer/src/http/handlers/*.cj` | admin/config/envfile/runtime/status/ssl/process/env | ❌ |

installer 的所有代码路径**零插件/零 skill 引用**。`relmgr.verifyReleaseAt()` 校验宿主骨架（`agentskills-runtime.exe / VERSION / start.bat / stop.bat`），不涉及插件。

### 2.2 runtime 宿主 —— 插件全生命周期在这里

| 阶段 | 文件 | 职责 |
|------|------|------|
| 脚手架生成 | `src/plugin/tools/plugingen/plugingen.cj` | 根据 plugin.yaml 生成技能目录 |
| 编译 | 在 `skills/<name>/` 下执行 `cjpm build` | 产出 `target/release/bin/skill_<name>.exe` |
| 启动加载 | `src/plugin/plugin_host_manager.cj` → `loadAll()` | 扫描 plugin.yaml → 依 mode 分三轨加载 |
| L3 进程轨 | `src/plugin/cordis_host_manager.cj` | cordis-cj 启动插件进程（PATH 注入在 L150-163） |
| L2 动态库轨 | `src/plugin/plugin_dylib_loader.cj` | SetDllDirectory 加载 .dll |
| 轻量化助手 | `src/plugin/lightweight_dep_helper.cj` | 独有依赖复制 + 引用计数 + PATH 前置 |
| 卸载 | `src/plugin/tools/pluginuninstall/pluginuninstall.cj` | 从 plugins.yaml 移除 + purge + **第四层独有依赖清理（本次新增）** |
| ~~发布~~ | **不存在** | ⚠️ 插件打包发布工具不存在 —— **这是 T-08 的真实落点** |

### 2.3 package_release —— 只打宿主包

`src/scripts/package_release/main.cj` 做的事：
1. 遍历 `target/release/bin/` 所有文件（**宿主的 DLL 和 exe**）
2. 流式 SHA256SUMS 生成
3. 打成 `agentskills-runtime-win-x64.tar.gz`（440MB 量级）

完全不涉及 `skills/` 目录或插件。

---

## 3. 插件发布包的现状（关键发现）

### 3.1 当前发布方式 —— 复制整个 skills 目录

插件发布 = 把 `skills/<name>/` 目录复制到目标机器。目录结构：

```
skills/
  sdd/
    plugin.yaml
    SKILL.md
    cjpm.toml
    src/main.cj
    src/cjpm_modules/...
    src/target/release/bin/
      skill_sdd.exe              ← 插件主二进制（60-100KB）
      libxxx.dll                  ← 依赖 DLL（可能几百 MB！）
      libyyy.dll
      ...
    src/target/release/lib/...
```

### 3.2 发布包臃肿的根因

`cjpm build` 编译时**必须拉全依赖源码并链接**。产物里的 `skill_<name>.exe` 同时带了运行时需要的所有 DLL 副本（包括 `plugin_spi.dll`、`f_base.dll`、`json4cj.dll` 等）。

**实测 `src/target/release/bin/` 目录大小**（2026-11-04 落盘统计）：源 `skills/**/target/release/bin/` 下共有 **674 个 DLL，合计 342.1 MB/份**；发布过程会复制两份（`bin/skills` 与 `skills`），即约 684 MB 原始数据重复进包。

### 3.3 轻量化要去掉的就是这些 DLL

```
修复前：发布包 = skill_sdd.exe + 280+ DLL + plugin.yaml + SKILL.md
       ≈ 500MB+

修复后：发布包 = skill_sdd.exe + plugin.yaml + SKILL.md + [uniqueDeps DLL]（如有）
       ≈ 100KB + 独有依赖
```

---

## 4. T-07/T-08 的最终定位（v1.3 落地后回写）

> v1.0 曾判断"打包工具不存在，需新建 `detect_unique_deps` / `package_plugin`"；v1.2 源码深读后
> 确认 `package_release` 已承担插件打包（PS-T029 只拷 exe、PS-LRT-01 拷资源、PS-SKILLS 整目录复制），
> 因此**取消新建工具**，改为在现有脚本内增量实现（已完成）。

### T-07: 独有依赖识别 → 打包期自动识别（不新建工具）

**落点**：`src/scripts/package_release/main.cj` 的 `handleUniqueDepsForSkill` + plugingen 两个模板写 `uniqueDeps: []` 占位。

**识别依据**：插件构建产物 `skills/<name>/target/release/bin/*.dll` vs 宿主 bin/ 的 DLL 文件名集合（不再解析 cjpm.toml，更贴近真实产物）。

**输出**：不写回 plugin.yaml（避免打包副作用），仅在日志给出 `[LW-OK] / [LW-COPY] / [LW-AUTO] / [LW-HINT] / [LW-MISS]`。

**与 installer 的关系**：零关系。纯打包脚本内逻辑。

### T-08: 发布包瘦身 → 现有 package_release 内加规则（不新建工具）

**落点**：`src/scripts/package_release/main.cj`：
- `isExcludedBy` 新增规则 1.5：`target/release/bin/` 下 `.dll/.so/.dylib` 一律排除；
- `runSkillCopyStep` 调用独有依赖随包逻辑；
- 末尾 `runLightweightVerifyStep` 做结构校验（`--strict-lw` 可中止）。

**发布包形态**：仍为宿主 `agentskills-runtime-win-x64.tar.gz` 内的 `skills/<name>/` 目录，只是把 DLL 从该目录去掉。
**不产出**独立插件 zip 与 `lightweight-manifest.json`——那属于未来插件安装器（见 §5）。

**与 installer 的关系**：installer 只解压 tar.gz，插件目录变瘦后自然变瘦，**零改动**。

---

## 5. installer 未来可能的关联点（非本次范围）

虽然本次轻量化不需要 installer 改动，但以下是后续演进时可能需要考虑的集成点：

| 场景 | installer 要做什么 | 时间点 |
|------|-------------------|--------|
| 宿主首次安装时**预装一批标准插件** | installer 解压 `<plugin-zips>/` 到 `<runtime-home>/skills/` | PcClientInstallProvisioning v3（新增 req） |
| 插件安装时**自动处理独有依赖** | 独立于 installer 的插件安装器复制 uniqueDeps DLL 到宿主 bin/ | plugin-installer 工具（未来独立 spec） |
| 插件卸载时**清理独有依赖** | 已由 pluginuninstall 第四层处理（本次 T-10 已实现） | ✅ 已覆盖 |

这些都属于 installer 功能扩展，应在各自的 SDD 工程里新增 spec（如 `PcClientInstallProvisioning` 的 REQ 扩展项），**不在本次 plugin-lightweight 范围内**。

---

## 6. 修正后的 tasks.md 建议

T-07 和 T-08 的"工具链"范围明确为 runtime 打包脚本域，与 installer 无关：

| 任务 | 最终描述（v1.3 已实现） | 落点 |
|------|-----------|------|
| T-07: 独有依赖识别 | 打包期对比"插件构建产物 DLL vs 宿主 bin/" ，声明优先 + 自动识别兜底 | `package_release/main.cj`（`handleUniqueDepsForSkill`）+ plugingen 模板占位 |
| T-08: 发布包瘦身 | `isExcludedBy` 规则 1.5 排除 `target/release/bin` 下动态库；独有依赖按需随包 | `package_release/main.cj`（`isExcludedBy` / `runSkillCopyStep`） |
| T-09: 瘦身校验 | 打包后逐技能复查"只允许 exe + 已登记独有 DLL"，`--strict-lw` 可中止 | `package_release/main.cj`（`runLightweightVerifyStep`） |

---

## 7. 关键引用计数保护机制（REQ-LW-006 的 installer 侧关联否定）

pluginuninstall 第四层清理（本次 T-10 实现）的核心假设：
- **installer 不管理插件生命周期** → 引用计数（plugin-unique-deps.json）放在宿主 bin/ 父目录，由 runtime 和 pluginuninstall 两个端维护
- **宿主自身 DLL 保护**：pc-install-manifest.json 由 installer 在宿主安装时生成，LightweightDepHelper.isDepInHostManifest() 读它来判断某个 dep 是否属于宿主（不能被插件卸载误删）
- 这是唯一涉及 installer 产物（pc-install-manifest.json）的关联点，但**installer 不需要知道引用计数的存在**

---

## 8. 最终结论

```
┌──────────────────────────────────────────────────────────────┐
│  plugin-lightweight 工程（本次）                               │
│  ├── runtime 宿主侧：LightweightDepHelper + PATH 前置          │
│  ├── 插件启动侧：CordisHostManager / PluginDylibLoader 增强   │
│  ├── 插件卸载侧：pluginuninstall 第四层独有依赖清理 ✅         │
│  ├── 插件打包侧：package_release 内加规则 1.5 + 独有依赖随包 ✅ │
│  └── 独有依赖识别/校验：package_release 内实现（无新工具）✅   │
│                                                              │
│  PcClientInstallerIntegration / PcClientInstallProvisioning  │
│  ├── 只管 runtime 宿主安装                                    │
│  ├── 产出 pc-install-manifest.json（被轻量化读）✅           │
│  └── 未来：可能新增"预装标准插件"REQ（非本次）                 │
│                                                              │
│  installer（ucInstaller.exe）                                 │
│  └── 本次零改动 ✅                                           │
└──────────────────────────────────────────────────────────────┘
```
