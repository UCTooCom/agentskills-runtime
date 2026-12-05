# 插件轻量化 —— 实测验证报告（T-09 / T-12）

**日期**：2026-11-04  
**工程**：plugin-lightweight  
**数据来源**：`log/release-log.txt`、`log/release-old.png`、`log/release-new.png`、`release/` 与 `target/release/` 落盘实测

---

## 1. 发布包体积（旧 vs 新）

| 指标 | 旧发布物 | 新发布物 | 变化 |
|------|---------|---------|------|
| 文件名 | agentskills-runtime-win-x64.tar.gz | 同 | — |
| 打包时间 | 2026/11/3 4:16 | 2026/11/4 13:45 | — |
| 体积 | **675,818 KB（660 MB）** | **495,923 KB（484 MB）** | **−179,895 KB（−175.7 MB，−26.6%）** |

> 说明：磁盘实测 `release/agentskills-runtime-win-x64.tar.gz` = 495,922 KB，与截图 495,923 KB 一致（取整差异）。

---

## 2. 瘦身是否按设计生效（落盘核对）

| 核对项 | 期望 | 实测 | 结论 |
|--------|------|------|------|
| 规则 1.5 排除宿主依赖 DLL | 发布 staging 的 `skills/**/target/release/bin/` 下 0 个 DLL | `target/release/bin/skills`：13,590 文件 / **DLL=0** / exe=6 | ✅ |
| 第二份副本同样瘦身 | `target/release/skills` 下 0 个 DLL | 13,590 文件 / **DLL=0** / exe=6 | ✅ |
| 被排除的源 DLL 规模 | 应等于"原本会重复进包"的量 | 源 `skills/**/target/release/bin` 下 **674 个 DLL，合计 342.1 MB**（两份副本 ≈ 684 MB 原始数据） | ✅ 与 −175.7 MB 压缩后收益相符 |
| L3 插件可执行文件保留 | 6 个 exe 进包 | 日志 `Packaged 6 L3 process plugin executable(s)`；落盘 exe=6 | ✅ |
| 技能资产不受影响 | 28 个白名单技能资产照常复制 | 日志：28 个技能、27,180 文件、缺失 0 | ✅ |
| SHA256SUMS | 正常生成 | 28,591 条目 | ✅ |
| 其它打包步骤未被破坏 | PS-T029 / PS-LRT-01 / installer / root 资源照常 | 日志四步齐全，installer 与 root resources 步骤均 `[OK]` | ✅ |

> `release/bin`、`release/skills` staging 在归档后被清理，故以 `target/release/bin/skills`、`target/release/skills`（打包输入目录）为落盘证据。

---

## 3. 独有依赖路径（[LW-DEP]/[LW-OK]/[LW-COPY]）触发情况

| 核对项 | 实测 | 结论 |
|--------|------|------|
| 日志中出现 `[LW-DEP]` / `[LW-OK]` / `[LW-COPY]` / `[LW-AUTO]` | **0 处** | 本次发布**无任何插件声明 `uniqueDeps`**，且所有插件构建产物 DLL 均为宿主 bin/ 已有副本 → 独有依赖路径未触发 |
| 向后兼容（无 `uniqueDeps` 的旧 plugin.yaml） | 全部 28 个技能正常打包，无报错 | ✅ 兼容 |

**偏差说明（重要）**：本次打包所用的 `package_release` 二进制是**上一版代码**（日志文案仍为"规则 1.5 已排除所有 DLL，瘦身生效"）。本次新增的：
- 独有依赖自动识别（`[LW-AUTO]` + `[LW-HINT]`）
- 打包后校验（`[LW-VERIFY]` 汇总 + `--strict-lw`）

**尚未参与本次打包**，需人工编译后重跑一次才能看到 `[LW-VERIFY]` 段落。这不影响已确认的瘦身结论（规则 1.5 行为未变）。

---

## 4. 与"设计预期 vs 实测"的偏差清单

| # | 设计预期 | 实测 | 判定 |
|---|---------|------|------|
| 1 | 技能目录只保留 exe | 达成（DLL=0，exe=6） | 符合 |
| 2 | 发布包体积显著下降 | −26.6%（−175.7 MB） | 符合 |
| 3 | `[LW-*]` 独有依赖日志按需出现 | 未出现（无独有依赖场景） | 符合预期，但代码路径待专项验证 |
| 4 | 打包后 `[LW-VERIFY]` 校验段落 | 本次未出现（旧二进制） | 待编译重跑 |
| 5 | 独立插件 zip（`{name}-lightweight-*.zip`） | 未产出（已移出本次范围，归未来插件安装器） | 设计已修正，非缺陷 |
| 6 | 自动识别只把"真独有"依赖随包 | 已加 `collectHostProvidedDlls`：同时扫描 `target/release/<dep>/`，避免 PS-SKILLS 早于 PS-T029 时把 cordis 系依赖误判为独有 | 代码已修正，待编译后重跑确认 |

---

## 5. T-12 端到端人工验证清单（待执行）

一次性判据（全部满足即 T-12 通过）：

1. **编译**：`cjpm build` 通过（含 `package_release` / `plugingen`）。
2. **重打包**：`package_release` 跑完后日志出现：
   - `[STEP] Lightweight verify (REQ-LW-008)...`
   - `[LW-VERIFY] 汇总: 插件二进制 6 个, 随包独有DLL 0 个, 二进制总体积 …`
   - `[LW-VERIFY] 结果: PASSED`
3. **解压到干净目录**：把 `agentskills-runtime-win-x64.tar.gz` 解压到无全局 PATH 干扰的新目录（不复用开发机 PATH）。
4. **启动宿主**：`start.bat` / `agentskills-runtime.exe` 正常启动，无 `ERROR_MOD_NOT_FOUND`。
5. **L3 进程轨**：6 个 process 插件全部加载成功（日志无 `CordisHostManager` 失败项），说明 PATH 桥接从宿主 bin/ 解析依赖成功。
6. **L2 动态库轨**：任一 `mode: sync` 插件加载成功（`SetDllDirectory` 生效）。
7. **独有依赖专项（可选但有价值）**：
   - 造一个测试插件，额外依赖一个宿主没有的包，`plugin.yaml` 不写 `uniqueDeps`；
   - 打包日志应出现 `[LW-AUTO]` + `[LW-HINT]`；
   - 解压后在干净环境启动，该插件正常加载；
   - 在 `plugin.yaml` 补登 `uniqueDeps` 后重新打包，日志应出现 `[LW-DEP]` + `[LW-COPY]`。
8. **卸载清理**：`pluginuninstall --name <测试插件> --purge --cleanup-deps`，日志出现第四层清理段落，独有 DLL 引用计数归零后从宿主 bin/ 删除。

---

## 6. 结论

- **瘦身目标已达成且证据充分**：发布包 −26.6%，插件二进制目录零宿主依赖 DLL，其它打包步骤未受影响，旧版 `plugin.yaml` 完全兼容。
- **剩余唯一未闭环项**：T-12 的运行期端到端（需编译后在新目录实跑一次），以及独有依赖路径的专项触发验证。
