# 系统及环境能力 Skill（system-env-capability）— 工程规格

> 状态：设计稿（待资源到位后实现）
> 提出：2026-09-16，作为 agentskills-runtime 主 Agent 能力感知层
> 关联：AGENTS.md `capabilities_skill: system-env-capability`、`Config.modelCapabilities`

## 1. 背景与动机

### 1.1 痛点（来自 2026-09-15 实测）

一次长程解题任务中，agent 找到题目图片却未提取就中断，并在过程中反复要求「OCR」。
根因有两层：

1. **模型能力信息缺失**：运行时只有 `MODEL_NAME` / `MODEL_CONFIG`，没有任何「模型是否支持视觉」的元数据。
   agent 与技能都无从得知 `deepseek-v4-1-flash` 已是原生多模态模型，只能按纯文本假设写死 OCR 降级。
2. **系统/环境能力不可见**：agent 不知道当前 OS、bash、浏览器、可用工具、关键环境变量是否齐备，
   往往在任务中途才暴露「这个能力没有」，造成无谓的中断与重试。

### 1.2 目标

提供一个在**系统启动时**运行的技能，采集「系统及环境能力清单」并写入可被发现的位置，
让主 Agent 和大模型能够：

- 知道**自己现在具备哪些能力**（OS / shell / 浏览器 / 模型及多模态 / 工具链 / 已装技能）；
- 知道**哪些能力缺失**，并据此提前提示用户补齐，或自主决定降级 / 替换策略；
- 知道**如何补充与获取新能力**（安装命令、插件市场、MCP 连接器、技能安装入口）。

## 2. 能力清单（Capability Manifest）结构

启动时产出一个结构化的能力清单（JSON / Markdown 均可，建议落盘到 `./runtime/capabilities.json` 并注入系统提示词）：

```jsonc
{
  "os":        { "platform": "windows|linux|macos", "version": "...", "arch": "x64|aarch64" },
  "shell":     { "bash": true, "pwsh": true, "node": "v22.22.2", "python": "3.13.12", "available": true },
  "browser":   { "available": false, "reason": "未检测到可自动化浏览器（Playwright/Chrome）" },
  "llm": {
    "provider": "deepseek",
    "model": "deepseek-v4-1-flash",
    "capabilities": ["vision", "tools", "reasoning"],   // 与 Config.modelCapabilities 一致
    "supports_vision": true
  },
  "env": { "required": ["DEEPSEEK_API_KEY", "MODEL_CONFIG"], "missing": ["DEEPSEEK_API_KEY"] },
  "tools": ["web_fetch", "code_interpreter", "mcp:<name>..."],
  "skills": ["long-running-task", "system-env-capability", "..."],
  "extension": {
    "how_to_add_tool": "通过 MCP 连接器 / 插件市场安装；命令示例见 README",
    "how_to_add_skill": "WorkBuddy 技能市场或 skill-creator 生成"
  }
}
```

## 3. 采集项与探测方法（设计，非实现）

| 维度 | 探测方式（建议） | 缺失时提示 |
| --- | --- | --- |
| OS / 架构 | `uname` / `os` 模块 / 注册表 | 通常具备，仅记录 |
| Shell | `which bash/pwsh`、`node -v`、`python -V` | 缺 node/python 提示安装 |
| 浏览器自动化 | 探测 Playwright/Chrome 进程或可执行文件 | 提示安装 Playwright 或连接浏览器 MCP |
| 大模型 | 读 `Config.MODEL_NAME` + `Config.modelCapabilities` | 缺 `vision` 时提示换多模态模型或启用 OCR 降级 |
| 关键环境变量 | 读 `Config.getEnv` 比对必需清单 | 列出 `missing` 并给出设置说明 |
| 工具 / 技能 | 枚举已注册工具与 `skills/` 目录 | 按需提示可安装的增强 |

## 4. 与运行时现有机制的关系

- **复用 `Config.modelCapabilities`**：清单中的 `llm.capabilities` 直接读 `Config.modelCapabilities`，
  `supports_vision` 读 `Config.modelSupportsVision()`，避免两套真相。
- **注入系统提示词**：主 Agent 的系统提示词在启动时附加该清单的精简版（尤其是 `missing` 与 `llm.capabilities`），
  使大模型在第一步就知道自己能/不能做什么。
- **技能自助补充**：清单的 `extension` 段给出「如何新增能力」的入口，agent 可据此引导用户，
  或在具备权限时调用安装流程（MCP 连接器 / 技能市场）。

## 5. 触发与生命周期

- **启动即采集**：宿主进程 `main` 在加载 `AGENTS.md` 与注册技能后，立即调用一次采集，结果缓存到内存与 `./runtime/capabilities.json`。
- **按需刷新**：环境变化（如用户安装了浏览器）后，可由命令或事件触发重新采集。
- **降级**：采集本身失败（如命令不可用）时，返回「部分能力未知」的清单，绝不因采集失败阻断启动。

## 6. 验收标准（实现后）

1. 进程启动日志中出现「capabilities collected: vision=..., browser=...」一行。
2. `./runtime/capabilities.json` 存在且 `llm.capabilities` 含 `vision`（当模型为 deepseek-v4-1-flash 且 `MODEL_CAPABILITIES` 含 vision 时）。
3. 当 `DEEPSEEK_API_KEY` 缺失时，清单 `env.missing` 列出它，且主 Agent 首轮即主动提示用户配置，而非任务中途报错。
4. 该清单被注入主 Agent 系统提示词（可通过日志或调试接口验证）。

## 7. 实现切入点（后续）

- 新增技能目录 `skills/system-env-capability/`，含 `SKILL.md` 与采集脚本（仓颉或宿主脚本）。
- 在宿主 `main` 的组合根注入：`capabilities = collectCapabilities(); promptConfig.injectSystemCaps(capabilities)`。
- 复用既有 `Config.parseIntEnv` / `getEnv` 模式读取必需环境变量。
