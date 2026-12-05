# pluginuninstall 使用手册

## 概述

`pluginuninstall` 是 agentskills-runtime 的插件卸载工具，与 `plugingen` 对称的确定性卸载工具，实现四层卸载模型（含轻量化方案的独有依赖清理第四层）。

**源码位置**：`src/plugin/tools/pluginuninstall/pluginuninstall.cj`

## 用法

```bash
# 基础卸载：从 config/plugins.yaml 精确移除条目（保留磁盘产物）
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall --run-args "--name <插件名>"

# 完整卸载：移除 YAML 条目 + 删除插件目录（源码 + target/ 构建产物 + 发布态 bin/skills/ 副本）
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall --run-args "--name <插件名> --purge"

# 进程轨插件需 --force 才会真删（否则只列出计划）
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall --run-args "--name <L3插件名> --purge --force"

# 只清理独有依赖（不删除插件本身，可与 --purge 独立使用）
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall --run-args "--name <插件名> --cleanup-deps --host-bin D:\\path\\to\\host\\bin"
```

## 选项

| 选项 | 说明 |
|------|------|
| `--name <插件名>` | 指定要卸载的插件名 |
| `--config <plugins.yaml 路径>` | 指定宿主加载清单路径（默认 `./config/plugins.yaml`） |
| `--purge` | 同时删除插件目录（进程轨需配合 `--force`） |
| `--force` | 允许 `--purge` 真正执行 process 轨的递归删除（否则只列计划） |
| `--cleanup-deps` | 显式执行独有依赖清理（轻量化方案第四层，可与 `--purge` 独立使用） |
| `--host-bin <路径>` | 宿主 bin 目录（独有依赖清理用，缺省从 `bin-root/bin` 推导） |
| `--force-dep` | 独有依赖清理时跳过"宿主 DLL 保护"的确认 |
| `--help, -h` | 显示帮助信息 |

## 四层卸载模型

| 层 | 操作 | 说明 |
|----|------|------|
| 运行时层 | `PluginManager.deactivate(pluginName)` | 停用运行时实例 → 触发 `onDeactivate` → `onUnload` → 逆序执行 `PluginContext.onCleanup` 清理栈 |
| YAML 条目层 | 从 `config/plugins.yaml` 精确移除条目 | 向前回溯注释/空行，向后删除到下一个条目；L3 进程轨同时移除 `config/cordis_process_plugins.yaml` |
| 静态资产层 | 删除插件目录 | `--purge` 时才执行；sync 轨删 `skills/{name}/` + 同步产物；L3 进程轨走 `--purge --force` 独立路径（删 `skills/{name}` 与发布态 `bin/skills/{name}`），且清理 PS-T016 遗留目录 `bin/plugins/{name}` |
| **第四层：独有依赖清理**（轻量化方案） | 按引用计数清理宿主 bin/ DLL | `--purge` 或显式 `--cleanup-deps` 触发；读 `plugin.yaml` 的 `uniqueDeps` → 逐项 `decRefCount` → 归零才删宿主 bin/ DLL；宿主自身 DLL（`pc-install-manifest.json` 内）被保护 |

### 第四层清理细节（REQ-LW-006）

```
对 plugin.yaml uniqueDeps 里声明的每个 depName：
  1. DLL 名归一化：lib{dep}.dll / .so / .dylib（与宿主 OS 对齐）
  2. 读 pc-install-manifest.json → isDepInHostManifest → true → [PROTECT] 跳过
  3. 递减 plugin-unique-deps.json 里的引用计数（depRefs[depName]）
  4. 数组归零 → 删除宿主 bin/{dllName} → [LW-CLEAN] 归零删除
  5. 数组非零 → [LW-REF] 仍被 N 个插件使用，跳过删除
```

**两个宿主侧保护**：
- `pc-install-manifest.json` 列的宿主自装 DLL（plugin_spi / fountain / cangjie-runtime / cordis_* …）绝不触碰
- 被其它插件共用的独有 DLL 只在最后一个插件卸载时才真正删除

**示例**：A、B 两插件共用 `my_sdk`。卸载 A 后宿主 bin/ 的 `libmy_sdk.dll` 仍在（计数 1）；再卸载 B 时才真删（计数归零）。

## 卸载安全机制

- **依赖检查**：卸载前检查是否有其他插件依赖该插件（`@Plugin.dependencies` 中声明），有依赖则拒绝卸载并提示依赖方插件名，或提供 `--force` 级联卸载
- **活跃 run 检查**：卸载有活跃业务请求的插件前，等待 in-flight 请求完成或提供 `--force` 强制中断
- **卸载幂等性**：重复卸载同一插件不应报错或产生副作用

## 与 plugin_deactivate 的关系

- `plugin_deactivate`：运行时停用（可重新激活），属 Agent 工具
- `pluginuninstall`：完整卸载（文件资产一并清理，需重新 plugingen 生成），属 CLI 工具

两者职责正交，不可混用。
