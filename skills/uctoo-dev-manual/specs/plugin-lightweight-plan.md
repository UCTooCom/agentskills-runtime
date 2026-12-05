# 插件轻量化方案（已实现）

> **版本**：v1.1（2026-11-04）
> **状态**：✅ 已落地并通过实测核对
> **替代文档**：完整工程文档位于 [plugin-lightweight/](../../specs/plugin-lightweight/)（含 research / spec / design / tasks / 验证报告 / 分析文档等），本文档是面向开发者的速查摘要。

## 实测收益

| 指标 | 旧发布物 | 新发布物 | 变化 |
|------|---------|---------|------|
| tar.gz 体积 | 675,818 KB（2026/11/3） | **495,923 KB（2026/11/4）** | **−179,895 KB（−26.6% / −175.7 MB）** |
| 技能二进制目录宿主 DLL | 674 个 / 342.1 MB | **DLL = 0** | 零宿主依赖副本 |

## 设计思想

插件发布包不再携带宿主已有的运行时依赖 DLL。宿主自身 bin/ 就包含全部运行时（plugin_spi / fountain / json4cj / cordis-cj …），进程插件通过 PATH 桥接、动态库插件通过 `SetDllDirectory` 从宿主 bin/ 解析依赖。

## 默认瘦身机制（零额外参数）

打包脚本 `src/scripts/package_release/main.cj` 的 `isExcludedBy` 规则 1.5 自动排除 `skills/{name}/target/release/bin/` 下所有 `.dll / .so / .dylib`。插件发布包因此只含：

```
bin/skills/{name}/
├── plugin.yaml          ← 含 uniqueDeps（如果有）
├── SKILL.md             ← AI 行为定义
├── scripts/             ← Python 降级后端 / 编排
├── COMPOSITION.yaml ... ← 其它技能资产
└── target/release/bin/
    └── skill_{name}.exe ← 唯一二进制（L3）
```

### 运行时 PATH / SetDllDirectory 桥接

| 轨道 | 桥接位置 | 机制 |
|------|---------|------|
| L3 进程隔离轨 | `CordisHostManager.prepareLightweightFor` / `toCordisEntry` | spawn 前把宿主 `bin/` 前置注入 `PATH` |
| L2 动态库轨 | `PluginDylibLoader.initializeDllSearch` | 宿主启动时一次调用 `SetDllDirectory(bin/)` |
| 宿主启动入口 | `src/app/main.cj`（loadAll 前） | 调 `setDllSearchDir` |

## 独有依赖处理（宿主没有的 DLL）

如果插件依赖宿主 bin/ 不提供的仓颉包，在 `plugin.yaml` 里声明 `uniqueDeps`：

```yaml
name: my_plugin
mode: process
command: ./skills/my_plugin/target/release/bin/skill_my_plugin.exe
uniqueDeps:
  - my_special_sdk
#region AutoCreateCode
description: ...
routes: ...
#endregion AutoCreateCode
```

声明放 header 区（保护区外），`plugingen` 重新生成不会覆盖。

**打包期 `package_release` 的 `handleUniqueDepsForSkill`**（REQ-LW-005 / REQ-LW-007）按三条路径处理：

| 来源 | 行为 | 日志标记 |
|------|------|----------|
| 声明 `uniqueDeps` 且宿主已有 | 不随包 | `[LW-OK]` |
| 声明但宿主没有 | 从 `libs/{dep}` 或 `{dep}@org` 构建产物取 DLL，写到技能目录两处副本 | `[LW-COPY]` |
| 未声明但插件构建产物里宿主没有（自动兜底 fail-safe） | 同样随包，避免发布缺库包 | `[LW-AUTO]` + `[LW-HINT]` 提示补登 |

> **顺序注意**：`PS-SKILLS` 在 `PS-T029`（cordis-cj DLL 复制）之前执行，所以宿主自身 DLL 检测同时扫 `target/release/bin` 与 `target/release/<dep>/`（见 `collectHostProvidedDlls`），避免把 cordis 系依赖误判为独有。

## 严格校验开关

打包末尾 `runLightweightVerifyStep`（REQ-LW-008）会独立复查 staging 目录。默认只报告；加 `--strict-lw` 发现未登记 DLL 即中止：

```bash
# 默认：报告但不中止
cjpm run --skip-build --name magic.scripts.package_release

# 严格模式（CI 用）
cjpm run --skip-build --name magic.scripts.package_release --run-args "--strict-lw"
```

日志末尾会看到：

```
[STEP] Lightweight verify (REQ-LW-008)...
  [LW-VERIFY] codelabs (L3): exe=1 随包独有DLL=0 体积=12 MB
  ...
  [LW-VERIFY] 汇总: 插件二进制 6 个, 随包独有DLL 0 个, 二进制总体积 78 MB
  [LW-VERIFY] 结果: PASSED（技能二进制目录下无未登记 DLL）
```

## 宿主安装/卸载时的独有依赖处理

**安装期**（宿主 `LightweightDepHelper`）：启动子进程前 `ensureUniqueDepsReady` 逐项检查宿主 bin/ 是否已有对应 DLL，没有则从开发环境 `libs/` 复制 + 写 `plugin-unique-deps.json` 引用计数。宿主 bin/ 自身 DLL（`pc-install-manifest.json`）被保护，绝不覆盖。

**卸载期**（`pluginuninstall`）：四层卸载的第四层负责独有依赖清理：

```bash
# 完整卸载：YAML 条目 + 目录 + 数据库痕迹 + 独有依赖清理
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall \
  --run-args "--name my_plugin --purge --cleanup-deps"
```

- `--cleanup-deps` 读 `plugin.yaml` 的 `uniqueDeps` + `plugin-unique-deps.json` 引用计数
- 计数归零才真正删除宿主 bin/ 的 DLL
- 宿主自身 DLL（plugin_spi / fountain / cangjie-runtime …）被保护，绝不触碰

## 向后兼容

- 没有 `uniqueDeps` 字段的旧 `plugin.yaml` 全部走自动兜底路径，打包不报错
- 旧"插件自带完整依赖 DLL"的发布包，宿主仍然能加载（PATH / SetDllDirectory 仍提供宿主 bin/ 作为附加搜索路径）
- 瘦身是**默认行为**，不改任何现有打包步骤（PS-T029 / PS-LRT-01 / SHA256SUMS / tar.gz）

## 完整工程文档索引

| 文档 | 位置 | 说明 |
|------|------|------|
| 完整 SDD 工程目录 | [specs/plugin-lightweight/](../../specs/plugin-lightweight/) | research / spec / design / tasks |
| 实测验证报告 | [verification-report.md](../../specs/plugin-lightweight/verification-report.md) | 实测数据 + T-12 端到端人工验证清单 |
| package_release 适配分析 | [package_release-adaptation-analysis.md](../../specs/plugin-lightweight/package_release-adaptation-analysis.md) | 四步链路分析 + 落地状态 |
| installer 集成分析 | [installer-integration-analysis.md](../../specs/plugin-lightweight/installer-integration-analysis.md) | 结论：installer 零改动 |
| Spike-1（SetDllDirectory 验证） | [SPIKE-1-RESULT.md](../../specs/plugin-lightweight/SPIKE-1-RESULT.md) | Windows API 验证 |
