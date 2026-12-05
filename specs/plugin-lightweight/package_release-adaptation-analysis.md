# package_release 与 release-skills.json 轻量化适配分析

**版本**：v1.0  
**日期**：2026-11-04  
**关联工程**：plugin-lightweight / plugin-system-enhancement

---

## 1. 源码位置

| 文件 | 角色 | 行数 |
|------|------|------|
| `src/scripts/package_release/main.cj` | runtime 宿主打包脚本（含插件目录复制） | 1850 |
| `skills/release-skills.json` | 随 runtime 发布的技能白名单配置 | 28 个白名单技能 |

---

## 2. package_release 完整技能打包链路（4 个步骤）

### 步骤 ① —— PS-T029：L3 进程插件 exe 打包（L1492-1543）

```
skills/{name}/target/release/bin/skill_{name}.exe
    ↓ 白名单过滤（release-skills.json 的 skills[]）
    ↓ Directory.walk + safeCopy
    ↓
bin/skills/{name}/target/release/bin/skill_{name}.exe
```

**关键发现**：这一步**只复制 exe，刻意不复制 DLL**（因为 cordis launchStdio 设了 PATH 让子进程从宿主 bin/ 找依赖）。✅ 轻量化方案与这一步完全一致。

### 步骤 ② —— PS-LRT-01：技能随包资源（L1415-1490）

```
skills/{name}/scripts/ + COMPOSITION.yaml + DATA_CONTRACT.yaml + AGENTS.md
    ↓ 白名单过滤
    ↓ safeCopy
    ↓
bin/skills/{name}/scripts/ + 各资源文件
```

资源文件（scripts/ / COMPOSITION.yaml / DATA_CONTRACT.yaml / OPS.md / README.md / AGENTS.md / agents）是**运行时读取的相对路径资产**，跟 DLL 无关，不受轻量化影响。

### 步骤 ③ —— PS-SKILLS：白名单技能整目录复制（runSkillCopyStep L505-589）

```
skills/{name}/ 整目录
    ↓ parseReleaseSkillsJson 读 release-skills.json 的 exclude + excludeFiles
    ↓ isExcludedBy 文件级过滤
    ↓ isPrunedSkillDir 目录级剪枝
    ↓ copySkillDirRec 递归复制
    ↓
bin/skills/{name}/ + skills/{name}/
```

**这是臃肿的根源！** 下面详细分析。

### 步骤 ④ —— cordis-cj 依赖 DLL 复制（L1550-1588）

```
target/release/{jsonvalue,cordis_core,cordis_host,cordis_plugin,gjson,tomlcj}*/
    ↓ Directory.walk + safeCopy
    ↓
bin/libxxx.dll
```

cordis-cj DLL 是**宿主 bin/** 里的（不归插件目录），轻量化后继续保留——宿主进程和插件子进程都从这里拿。

---

## 3. 臃肿根因：PS-SKILLS 的 isExcludedBy 没排除 DLL

### isExcludedBy 规则（L395-426）

| 规则 | 排除什么 | 能排除 DLL？ |
|------|---------|-------------|
| 1 | `target/` 下**只保留** `target/release/bin` | ❌ target/release/bin 放行，dll 进去了 |
| 2 | 文件名精确命中 excludeFiles（`jsonvalue.examples.basic.exe`） | ❌ 只排除特定 example |
| 3 | `.cjo` 中间对象文件 | ❌ dll 不是 .cjo |
| 3.5 | `.log` 日志文件 | ❌ dll 不是 .log |
| 4 | 目录名段命中 exclude（src/.git/node_modules...） | ❌ dll 不在这些目录下 |

### 实测：一个插件目录的 target/release/bin 内容

```
skills/sdd/target/release/bin/
├── skill_sdd.exe          ← 只有 ~60KB（需要）
├── libcangjie-runtime.dll  ← ~12MB（宿主 bin/ 已有！）
├── libcangjie-stdx.dll     ← ~30MB（宿主 bin/ 已有！）
├── libf_base.dll           ← 宿主 bin/ 已有
├── libf_orm.dll            ← 宿主 bin/ 已有
├── libplugin_spi.dll       ← 宿主 bin/ 已有
├── libcordis_core.dll      ← 宿主 bin/ 已有
├── libjson4cj.dll          ← 宿主 bin/ 已有
├── libjsonrpc.dll          ← 宿主 bin/ 已有
├── libstdx-async.dll       ← 宿主 bin/ 已有
├── ...（宿主全部 DLL 的副本）
└── jsonvalue.examples.basic.exe  ← 已被 excludeFiles 排除
```

**臃肿规模**：假设宿主 bin/ 有 280 个 DLL（~500MB），每个插件的 target/release/bin/ 里会有其中绝大部分的副本。如果发布包有 5 个插件，**仅插件 DLL 重复就 2-3GB**。

---

## 4. 轻量化对 package_release 的 3 处改动

### 改动 1：isExcludedBy 加 DLL 排除规则

```
当前（L395-426）：
  target/release/bin/ → 全部放行
  ↓
修改后：
  target/release/bin/ → 放行 exe + plugin.yaml + 非 DLL 文件
                        ↓ 排除 .dll / .so / .dylib（宿主依赖已在 bin/）
```

**代码位置**：`isExcludedBy` 函数 L401-404 附近新增：

```cangjie
// 规则 1.5：target/release/bin 下的 DLL 一律排除（宿主 bin/ 已包含全部运行时依赖）
// 插件独有依赖 DLL 在改动 3 中单独处理
if (r.startsWith("target/release/bin/")) {
    let lower = base.toLower()
    if (lower.endsWith(".dll") || lower.endsWith(".so") || lower.endsWith(".dylib")) {
        return true
    }
}
```

### 改动 2：PS-SKILLS 只收集必要文件（不再整目录递归）

当前：`copySkillDirRec` 递归复制 skills/{name}/ **全部内容**（除了 exclude 掉的）
轻量化后：改为**清单式收集**：

```
对每个白名单技能：
  skills/{name}/plugin.yaml       ← 必需（所有模式）
  skills/{name}/SKILL.md          ← 必需（技能文档）
  skills/{name}/AGENTS.md         ← 如果有
  skills/{name}/scripts/          ← 如果有（LRT-01 资源）
  skills/{name}/COMPOSITION.yaml  ← 如果有（LRT-01 资源）
  skills/{name}/DATA_CONTRACT.yaml ← 如果有（LRT-01 资源）
  skills/{name}/OPS.md            ← 如果有
  skills/{name}/target/release/bin/skill_{name}.exe  ← L3 进程轨必需
  skills/{name}/target/release/bin/{uniqueDep DLLs}  ← 改动 3 单独处理
```

**好处**：改动 1 + 改动 2 把 PS-SKILLS 的复制范围从"整目录递归"收缩到"清单式"。即使有遗漏，清单式也天然只复制必要文件。

### 改动 3：独有依赖 DLL 单独处理（T-08）

新增步骤（runSkillCopyStep 内）：

```
对每个白名单技能：
  读 skills/{name}/plugin.yaml → uniqueDeps
  如果 uniqueDeps 非空：
    对每个 depName：
      宿主 bin/ 有 lib{depName}.dll？
        → 有：什么都不做（runtime bin 天然依赖）
        → 没有：从 libs/{depName}/target/release/bin/ 复制到
                bin/skills/{name}/target/release/bin/
                （随插件发布包一起，因为宿主 bin/ 不包含这个独有依赖）
```

这步**只在插件确实声明了 uniqueDeps 时触发**。绝大部分插件（只用宿主标准依赖）完全不受影响。

### 改动 4（可选增强）：生成插件 manifest

在改动 3 之后，可选生成 `lightweight-manifest.json` 写入插件目录：

```json
{
  "pluginName": "sdd",
  "version": "0.0.29",
  "mode": "process",
  "entryExe": "target/release/bin/skill_sdd.exe",
  "uniqueDeps": [],
  "depResolutionStrategy": "host-bin-path"
}
```

manifest 是**运行时诊断辅助**，不是必需——宿主 CordisHostManager 已经从 plugin.yaml 读 uniqueDeps，manifest 主要用于后续独立插件安装器（不在本次范围）。

---

## 5. 改动范围汇总

| 位置 | 改动类型 | 行数变化 | 关联 REQ |
|------|---------|---------|---------|
| `isExcludedBy` | 新增规则 1.5 | +5 行 | REQ-LW-003（发布包裁剪） |
| `runSkillCopyStep` | 从整目录递归改为清单式收集 | -80 行（简化）+30 行（清单逻辑） | REQ-LW-003 |
| `runSkillCopyStep` | 新增独有依赖 DLL 处理 | +40 行 | REQ-LW-005（独有依赖） |
| `release-skills.json` | 不变 | 0 | — |

**总增量约 75 行，总删除约 80 行（净减 5 行）**。package_release 本身不重写——只是在现有逻辑上加两条规则 + 一个新步骤。

---

## 6. 不改动的清单

| 函数/步骤 | 为什么不动 |
|-----------|----------|
| PS-T029（L3 exe 打包，L1492-1543） | 本来就只拷 exe，跟轻量化一致 |
| PS-LRT-01（技能资源打包，L1415-1490） | scripts/ 等资源跟 DLL 无关 |
| 宿主 DLL 批量复制（magic/f_*/cordis-cj 等） | 宿主 bin/ 的 DLL 是 runtime 骨架，必须保留 |
| generateSha256Sums | 完整性校验，不关心内容 |
| tar.gz 打包 | 不关心内部结构 |
| cordis-cj DLL 单独步骤（L1550-1588） | 归宿主 bin/，不归插件目录 |

---

## 7. 与 installer 的关系（零）

installer 解压 runtime tar.gz 时**不关心 skills/ 内部结构**——它只把 archive 解压到目标目录。插件目录结构变瘦身后，installer 解压出的目录自然就瘦了。不需要 installer 侧任何改动。

---

## 8. 与 pluginuninstall 的关系（已覆盖）

pluginuninstall 第四层清理（T-10）已经在卸载时：
1. 读 plugin.yaml uniqueDeps
2. 减宿主 bin/ 里的引用计数
3. 归零则删除宿主 bin/ 下的独有 DLL

**轻量化后这层逻辑完全不变**——它处理的是宿主 bin/ 里的独有 DLL（不是插件目录里的）。插件卸载时插件目录（bin/skills/{name}/）被 purge，宿主 bin/ 里的独有 DLL 由第四层清理。

---

## 9. 验证清单

package_release 改动后的验收：

- [ ] **单个插件瘦身**：codelabs 插件发布包大小从 ~100MB 降到 ~200KB（只有 exe + plugin.yaml + SKILL.md + scripts/）
- [ ] **依赖零重复**：bin/skills/codelabs/target/release/bin/ 下**零 DLL**（只有 skill_codelabs.exe）
- [ ] **独有依赖保留**：如果某个插件声明了 uniqueDeps: [my_sdk]，且宿主 bin/ 没有 libmy_sdk.dll → 插件目录里应有它
- [ ] **向后兼容**：旧版整目录发布包继续能工作（DLL 仍然在，cordis 优先用 PATH）
- [ ] **白名单不变**：release-skills.json 不需要任何修改
- [ ] **cordis 正常启动**：发布包解压后 cordis launchStdio 能启动 process 插件（PATH 自动从宿主 bin/ 解析 DLL）
- [ ] **SHA256SUMS 正确**：manifest 里的条目数减少、值正确（因为文件少了）
- [ ] **tar.gz 体积显著缩小**：如果 5 个白名单插件都有臃肿目录，tar.gz 应该减少 1-2GB

---

## 10. 与原 T-07/T-08 定位的关系

原 tasks.md T-08 是"新建 package_plugin 插件打包工具"。

**实际发现**：package_release 已经承担了宿主打包 + 技能复制的职责。轻量化不需要新建独立 package_plugin——只需要在现有 package_release 的技能复制逻辑上加两条规则。**T-08 修正为"修改 package_release 的 runSkillCopyStep"**。

同理 T-07（detect_unique_deps）——轻量化运行时不需要它。uniqueDeps 可以：
1. **开发期**：插件开发者手工写（轻量）
2. **编译期辅助**：package_release 在打包时自动对比插件 target/release/bin/ 的 DLL vs 宿主 bin/ 的 DLL，差集写入 plugin.yaml 的 uniqueDeps 字段（可选的增强）

**先做 MVP（手工写 uniqueDeps + package_release 加规则），后续再考虑 detect_unique_deps 自动化**。

---

## 11. 落地状态与实测核对（v1.3，2026-11-04）

### 11.1 已落地的改动

| 改动 | 文件 | 状态 |
|------|------|------|
| 规则 1.5（排除 `target/release/bin/*.dll`） | `main.cj` `isExcludedBy` | ✅ 已实现并在实测中生效 |
| 独有依赖"声明优先 + 自动识别兜底"随包 | `main.cj` `handleUniqueDepsForSkill` | ✅ 已实现（待编译后验证触发日志） |
| 打包后轻量化校验 + `--strict-lw` | `main.cj` `runLightweightVerifyStep` | ✅ 已实现（待编译后验证输出） |
| 脚手架模板 `uniqueDeps: []` 占位 | `PluginGenerator.cj` / `CrudPluginGenerator.cj` | ✅ 已实现 |
| `lightweight-manifest.json`（改动 4） | — | ❌ 未实现（判定为非必需：宿主从 plugin.yaml 读 uniqueDeps；归未来独立插件安装器） |
| 独立插件 zip（改动 2 的清单式收集） | — | ❌ 未实现（已移出范围：发布包形态为宿主 tar.gz 内的 skills 目录） |

### 11.2 实测数据（详见 verification-report.md）

| 指标 | 数值 |
|------|------|
| tar.gz | 675,818 KB → 495,923 KB（−175.7 MB / −26.6%） |
| 发布 staging 的插件 DLL | 0（`target/release/bin/skills` 13,590 文件，DLL=0，exe=6） |
| 被排除的源 DLL | 674 个 / 342.1 MB（两份副本合计约 684 MB 原始数据） |
| 白名单技能 / 复制文件 / SHA 条目 | 28 / 27,180 / 28,591 |

### 11.3 偏差

- 本次实测所用二进制约为上一版代码，`[LW-DEP]/[LW-OK]/[LW-COPY]/[LW-AUTO]/[LW-VERIFY]` 均未出现在日志中（无插件声明 uniqueDeps，且新代码未编译）。需编译后重跑一次确认这些段落。
- 由于发布 staging 在归档后被清理，落盘证据改用打包输入目录 `target/release/{bin/,}skills`。
