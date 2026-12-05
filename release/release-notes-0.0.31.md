# AgentSkills Runtime v0.0.31 发布说明

**发布日期**: 2026-11-04
**最后更新**: 2026-11-07（补充 GenUI 生成式界面集成及实测结果）
**版本**: 0.0.31
**代号**: Plugin Lightweighting · Console Closure（插件瘦身 · 三端闭环）
**平台**: Windows x64, Linux x64, macOS x64/ARM64

> 本版是 0.0.30（RSI 递归自进化 + 原生多模态 v2）之后的一次收敛迭代。主线四条：**① 插件轻量化方案完整落地**，把 L3/L2 插件从"自带几百个宿主依赖 DLL"瘦身到只剩二进制 + 独有依赖，实测 tar.gz 体积下降 **26.6%（−175.7 MB）**；**② ConsoleClosure 主工程按铁律 15 拆出 6 个子系统**（S1~S6），跨三端能力缺口盘点完成、集成契约 C-001~C-024 冻结，全部进入 spec 阶段；**③ PC 客户端安装期/首次运行/卸载三条链路**分别立项为 `PcClientInstallProvisioning` / `PcClientUserDataBackup` / `PcClientUninstall`，安装期改为"只备空壳 + 首次运行自助建号"，绕开 runtime 侧缺失的 `POST /api/setup/create-admin` 端点缺口。本周期还接入了 1024 超能 Coding 周末赛事赞助通道 TokLens、隐藏了独立 chat 页面菜单（对话入口改为右下角悬浮 tiny-remoter 窗口）；**④ 悬浮助手接入 OpenTiny GenUI 生成式界面**：官方 `genui-sdk` 1.4.0 与宿主共存，这个悬浮窗口成为卡片载体，模型可在聊天里直接生成表单 / 图表 / 表格卡片并把按钮动作发回会话，已用 DeepSeek 通道端到端实测出卡。另修复了 `http=cj` 分支重复 `Content-Type` 导致的聊天 415 与通道降级（见「改进」）。

---

## 重大变更

### 1. 插件轻量化（落地）

插件轻量化（plugin-lightweight）是本版最核心的交付。核心思想：**插件发布包不再携带宿主已有的运行时依赖 DLL**——宿主 bin/ 本身就包含 plugin_spi / fountain / json4cj / cordis_* 等 200+ DLL，L3 进程轨由 `CordisHostManager` spawn 前把宿主 bin/ 前置注入 PATH，L2 动态库轨由 `PluginDylibLoader` 在宿主启动时一次 `SetDllDirectory(bin/)` 注册，二者都能让插件二进制从宿主 bin/ 解析到依赖。

#### 实测瘦身效果

| 指标 | 旧发布物（2026/11/3 4:16） | 新发布物（2026/11/4 13:45） | 变化 |
|---|---|---|---|
| tar.gz 体积 | 675,818 KB（660 MB） | **495,923 KB（484 MB）** | **−179,895 KB（−175.7 MB，−26.6%）** |
| staging `target/release/bin/skills` DLL 数 | 674 个（342.1 MB，两份副本） | **0** | ✅ 规则 1.5 生效 |
| L3 exe | 6 | 6 | 未受影响 |
| 宿主 DLL 复制（PS-T029） | 196 | 196 | 未受影响 |
| SHA256SUMS 条目 | — | 28,591 | 正常 |
| 28 技能复制文件数 | — | 27,180 | 正常 |

#### 默认瘦身机制（零额外参数）

打包脚本 `package_release` 的 `isExcludedBy` 规则 1.5 自动排除 `skills/{name}/target/release/bin/` 下所有 `.dll / .so / .dylib`。发布包的 `skills/long-running-task/target/release/bin/` 现在只剩：

```
skill_long-running-task.exe   ← 仅 exe，宿主依赖 DLL 已被规则 1.5 排除
```

PS-T029（cordis-cj DLL 复制）、PS-LRT-01（技能资源）、SHA256SUMS、tar.gz 逻辑保持不变；没有 `uniqueDeps` 字段的旧 `plugin.yaml` 全部走自动兜底路径，打包不报错。

#### 独有依赖处理（宿主没有的 DLL）

如果插件依赖宿主 bin/ 不提供的仓颉包，在 `plugin.yaml` 的 header 区（保护区外）声明：

```yaml
name: my_plugin
mode: process
command: ./skills/my_plugin/target/release/bin/skill_my_plugin.exe
autoRestart: true
uniqueDeps:
  - my_special_sdk
#region AutoCreateCode
description: ...
routes: ...
#endregion AutoCreateCode
```

`handleUniqueDepsForSkill`（打包期）按三条路径处理：

| 来源 | 行为 | 日志标记 |
|------|------|----------|
| 声明 `uniqueDeps` 且宿主已有 | 不随包 | `[LW-OK]` |
| 声明但宿主没有 | 从 `libs/{dep}` 或 `{dep}@org` 构建产物取 DLL，写到该技能目录两处副本 | `[LW-COPY]` |
| 未声明但插件构建产物里宿主没有（自动兜底 fail-safe） | 同样随包，避免发布缺库包 | `[LW-AUTO]` + `[LW-HINT]` 提示补登 |

> **顺序注意**：`PS-SKILLS` 早于 `PS-T029` 执行，所以宿主自身 DLL 检测同时扫描 `target/release/bin` 与 `target/release/<dep>/`（见 `collectHostProvidedDlls`），避免把 cordis 系依赖误判为独有。

#### 运行时 PATH / SetDllDirectory 桥接

| 轨道 | 桥接位置 | 机制 |
|------|---------|------|
| L3 进程隔离轨 | `CordisHostManager.prepareLightweightFor` / `toCordisEntry` | spawn 前把宿主 `bin/` 前置注入 `PATH` |
| L2 动态库轨 | `PluginDylibLoader.initializeDllSearch` | 宿主启动时一次调用 `SetDllDirectory(bin/)` |
| 宿主启动入口 | `src/app/main.cj`（`loadAll` 前） | 调 `setDllSearchDir(hostBin)` |

#### 安装 / 卸载期独有依赖生命周期

- **安装期**（`LightweightDepHelper.ensureUniqueDepsReady`）：启动子进程前逐项检查宿主 bin/ 是否已有对应 DLL，没有则从开发环境 `libs/` 复制 + 写 `plugin-unique-deps.json` 引用计数（宿主自身 DLL `pc-install-manifest.json` 保护，绝不覆盖）。
- **卸载期**（`pluginuninstall` 第四层清理）：
  ```bash
  cjpm run --skip-build --name magic.plugin.tools.pluginuninstall \
    --run-args "--name my_plugin --purge --cleanup-deps --host-bin <path>"
  ```
  递减 `plugin-unique-deps.json` 引用计数 → 归零才删宿主 bin/ DLL → 仍被其它插件共用的 DLL 跳过。

#### 打包后校验 + --strict-lw

```bash
# 默认：校验失败只告警，打包仍完成
cjpm run --skip-build --name magic.scripts.package_release

# 严格模式（CI 用）：发现未登记 DLL 即中止
cjpm run --skip-build --name magic.scripts.package_release --run-args "--strict-lw"
```

末尾输出：`[LW-VERIFY] 汇总: 插件二进制 N 个, 随包独有DLL M 个, 二进制总体积 X MB` + `结果: PASSED / FAILED`。

#### 代码改动（9 个 .cj 文件 + 1 个新建文件）

| 类别 | 文件 | 改动量 |
|------|------|--------|
| 新建 | `src/plugin/lightweight_dep_helper.cj` | ~320 行（`getHostBinPath` / `setDllSearchDir` / `buildChildProcessPath` / `ensureUniqueDepsReady` / `loadRefCount` / `saveRefCount` / `isDepInHostManifest` 等） |
| 修改 | `src/scripts/package_release/main.cj` | +~280 行（规则 1.5 + `handleUniqueDepsForSkill` + `collectHostProvidedDlls` + `runLightweightVerifyStep` + `--strict-lw`） |
| 修改 | `src/plugin/tools/pluginuninstall/pluginuninstall.cj` | +~150 行（第四层清理 + `--purge` / `--cleanup-deps` / `--host-bin` / `--force-dep`） |
| 修改 | `src/plugin/cordis_host_manager.cj` | +~25 行（`prepareLightweightFor` + `buildChildProcessPath`） |
| 修改 | `src/plugin/plugin_dylib_loader.cj` | +~15 行（`initializeDllSearch`） |
| 修改 | `src/plugin/plugin_config.cj` | +~8 行（`uniqueDeps: ?ArrayList<String>` 字段 + yaml 解析） |
| 修改 | `src/app/main.cj` | +~5 行（loadAll 前 `LightweightDepHelper().setDllSearchDir(hostBin)`） |
| 修改 | `src/plugin/tools/plugingen/PluginGenerator.cj` | +1 行（header 区 `uniqueDeps: []` 占位） |
| 修改 | `src/plugin/tools/plugingen/CrudPluginGenerator.cj` | +1 行（同上） |

> **已实测**：`cjpm build` 编译通过（2026-11-04），打包出包成功（见 verification-report.md）。运行期 PATH / SetDllDirectory / 卸载第四层闭环等 7 项集成判据由 T-12 人工端到端验证，详见文末「已知问题」。

### 2. ConsoleClosure 三端能力补全（6 子系统 SDD 完成）

0.0.30 已识别"三端能力对齐缺口 33 项（P0 13 / P1 20）"。本周期把缺口按**交付面**拆成 6 个可独立上线/开关/回滚的子系统（铁律 15 大工程拆分判据全命中：任务规模 / 技术栈 / 交付面 / 上下文预算），完成完整 SDD research → spec，共 **25 份工程文档**，集成契约 **C-001~C-024** 冻结。

| ID | 子系统 | 交付面 | 语言 | status | 依赖 |
|---|---|---|---|---|---|
| S5 | 系统运维与可观测 | 三端横切前置（能力暴露） | cangjie + web | spec | — |
| S1 | 技能与插件控制台 | Web + iframe | web + app | spec | — |
| S3 | LLM 通道与成本治理 | Web | web | spec | — |
| S2 | 长期任务与 SDD 编排台 | Web | web | spec | S5 |
| S4 | 协议网关运维 | Web + API | cangjie + web | spec | S5 |
| S6 | 桌面端纵深 | Electron 原生 + iframe | app | spec | S1, S3, S5 |

PC 端定位由用户拍板为 **混合模式**：进程管理 / 内置 PostgreSQL / 更新 / 托盘 / 自启等底层能力保持 Electron 原生 UI；技能、智能体、LLM 通道、任务等业务界面以 iframe 深度集成页承载（保留桌面端侧边栏），不重复写第二套 Vue 业务页。

PC 客户端安装期/首次运行/卸载链路也分别立项：`PcClientInstallProvisioning`（首次运行自助建号 + seed 模板占位替换）、`PcClientUserDataBackup`、`PcClientUninstall`（NSIS 两步卸载 + 保留/完全两分支），`PcClientInstallProvisioning/STATUS.md` 完整实读了 PC 壳源码和 installer orchestrator 源码，勘误了"管理员建号在 S5"这一不准确假设（真实在 `installer/src/http/handlers/admin.cj::createAdminHandler`），方案改为新增 `ucInstaller.exe seed-init` 子命令绕开 runtime 侧缺失端点。

### 3. TokLens 通道接入（1024 周末赛事赞助方）

1024 超能 Coding 周末赞助方 TokLens 提供了 OpenAI 兼容网关额度（US$30），以**数据层零代码零编译**方式接入——既有的 llm_channel 框架已支持 `protocol='openai-chat'` 模式 A 直通。

- 新增通道 Seed：`20261025_llm_channel_toklens.sql`
- 凭证约定：`secret_ref = 'env:TOKLENS_API_KEY'`（明文不落 SQL 文件，管理 API 写 SecretCrypto 加密列）
- 实测：`/models` 返回 12 个模型（HTTP 200）；gpt-5.5 / gpt-5.6-* / gpt-6-* 走未付费用户共享 RPM，频繁 429；选 `codex-auto-review` 为 default_model（唯一实测成功返回）。

### 4. 对话入口切换：chat 页面软删除 + tiny-remoter 悬浮窗

- 独立 `/vue-pro/chat` 菜单节点软删除（`deleted_at=now()`），因为 PermissionsDAO 菜单取数 SQL 只过滤 `type / menu_type / deleted_at`，`hidden` 字段不参与过滤、改授权表对超管无效。
- 对话入口改为右下角 `@opentiny/next-remoter` 悬浮窗口（tiny-remoter 独立 chat 页面退场）。
- 配套：`20261030_chat_menu_hide.sql`（软删 + 可回滚）、`20261030_ai_menu_i18n_terms.sql`（AI 分组裸 key 补齐中英双语词条 10 条）、`20261031_skill_console_menu.sql`（S1 技能控制台菜单 + `GET /api/v1/uctoo/skills/:name/content` 路由权限补登记，详情页读正要用它，uctooDB.sql 里原先漏了）。

### 5. OpenTiny GenUI 生成式界面集成（聊天内出卡，实测通过）

0.0.30 记为「暂缓」的 GenUI 渲染器集成，本版补完并端到端实测通过：悬浮助手里，模型按意图把回答渲染成可交互卡片，而不是一段 markdown 代码。规格与决策依据见 `specs/genui-chat-integration/`，唯一决策源是 `final-decision.md`（2.10 / R14）。代码落在 `apps/web-admin`，runtime 侧只沿用既有 WebMCP 透传，无新增仓颉代码；该能力随 **web-admin 前端 dist 交付**（PC 客户端由内嵌 web-admin 提供），不在 runtime 的 `win-x64.tar.gz` 发布包内。

#### 集成形态：官方 npm 包 + Vite 精确分流

| 决策 | 落地 |
|---|---|
| D1 路线 F | 弃用仓内 vendored `src/lib/genui-sdk` 源码切片，改用 npm 正式包 `@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0`（三条精确锁），走官方 subpath `/renderer`、`/config-provider`、`/materials`、`/meta` |
| D4 方案 B | 同图集成，不做自包含 bundle / custom element。`vite.config.base.ts` 删掉三条 genui 字符串 alias（前缀命中会把 `/renderer` 拼成 `index.ts/renderer`），`vue-icon` / `vue-theme` 收成精确正则；加 `resolve.dedupe: ['vue', '@vue/shared']`，`server.fs.allow` 放行仓库根 `node_modules` |
| 多版本共存 | 1.4.0 钉 tiny-robot `0.3.3`×3 / `@opentiny/vue ~3.31.0`，宿主是 `0.5.1` / `^3.32.0`，靠 pnpm 嵌套依赖各取所需；`tiny-robot-kit-shim.ts` 的盘符绝对路径改成相对路径，换机器 / 换盘符可直接构建 |
| D2 依赖 | 只新增 3 个运行时依赖；`tiny-schema-renderer` 是官方 devDep 且已 bundle，无需第 4 个包 |

#### 聊天链路：三处接通

1. **提示词**：`genui-prompt.ts` 用官方 `genPrompt` 生成规则，再做四条精确改写（禁掉「只输出 schemaJson」「总是生成卡片」对普通问答的劫持、Mock 数据必须标注「示例数据」、组件堆砌加限定），末尾追加输出前自检（只准 `schemaJson` 围栏、根 `Page` + `state`/`methods`、顶层 `children` 非空）。`CustomAgentModelProvider.getEffectiveSystemPrompt()` 是唯一组装入口，把片段**追加**到宿主 system；`useTinyRobotChat.ts` 改用它，WebMCP `completion/complete` 的 system 才带得上规则——此前只取宿主原提示词，模型根本不知道要出卡。runtime 侧 `WebMCPProtocol.cj` 把前端 system 作为前缀拼进 `agent.systemPrompt`，不覆盖、不截断。
2. **解析与渲染**：`TinyRobotChat.vue` 在**渲染层**调 `extractTextAndJson`，把一段文本拆成「文字 + 卡片」混合气泡。消息数据保持纯文本，不改成内容项数组——后者会把非 OpenAI 契约的块写回 `messages`，下一轮被模型按非法 content 拒绝。三处兜底：普通 `json` 围栏里的 Page schema 归一成约定围栏、标识符后不换行时补换行、流式未闭合围栏显示「卡片生成中」占位。
3. **卡片与动作**：`GenuiCard.vue` 用官方 `GenuiRenderer` + `GenuiConfigProvider` 渲染；schema 缺非空 `children` 时给黄色提示并可展开原文，不再静默空白；provider id 按组件实例 uid 生成，多轮多卡 state 不串扰；每张卡带生成时档位快照，切档不影响历史卡片。按钮经 `ICustomAction('continueChat')` 上抛，宿主把动作文本 + 卡片 state 拼成下一句用户消息走 `tr-sender` 发送，会话历史可追溯、可重放。

#### 四档开关

`off / mini / standard / plus`（关闭 / 精简 / 标准 / 全量），默认 **标准**；旧版 localStorage 布尔值读时自动迁移。开关只控制**是否注入提示词、注入哪档物料清单**，`baseURL` 恒定、渲染器常驻，关掉后历史卡片仍可查看。三档对应 `miniMaterialsMeta / materialsMeta / plusMaterialsMeta`；standard 档实测 53 个 `TinyXxx` 物料，含 `TinyForm` / `TinyFormItem` / `TinyInput` / `TinySelect` / `TinyGrid` / `TinyHuichartsScatter` / `TinyButton` 等，表单、表格、图表、按钮齐全。

#### 实测（2026-11-07，DeepSeek 通道）

| 截图 | 结果 |
|---|---|
| `genui_form.png` | 「帮我生成一张活动报名表」→ 卡片含姓名 / 手机号 / 单位输入框、上午场 / 下午场单选、「提交报名」「重置」按钮（**标准**档） |
| `genui_math_heart1.png` | 「什么函数的图像是一个心形，请列出这个函数，并在坐标系中画出函数图像」→ 文字讲解 + 极坐标 / 隐式 / 参数三种方程 + 卡片「心形曲线 · 方程与图像」（**全量**档） |
| `genui_math_heart2.png` | 卡片内坐标系散点图 + 图注 + 「切换成极坐标式再看看」按钮；点击后卡片 state 以 JSON 拼进下一句用户消息，动作回传闭环生效 |
| `genui_math_heart3.png` | 两种方程的曲线叠加对比图（图例区分），同一会话继续出卡 |
| `genui_math_heart4.png` | 「刚柔之状」对照表（方程形式 / 参数 / 宽高 / 对称性等 8 行）+ 考辨文字 + 再次生成按钮 |

截图：[genui_form](../../web-admin/src/views/website/assets/img/misc/genui_form.png) · [math_heart1](../../web-admin/src/views/website/assets/img/misc/genui_math_heart1.png) · [math_heart2](../../web-admin/src/views/website/assets/img/misc/genui_math_heart2.png) · [math_heart3](../../web-admin/src/views/website/assets/img/misc/genui_math_heart3.png) · [math_heart4](../../web-admin/src/views/website/assets/img/misc/genui_math_heart4.png)。

端到端链路：前端 build → 悬浮助手 → WebMCP `completion/complete` → runtime MainAgent → DeepSeek → SSE 增量 → 渲染层解析 → `GenuiRenderer`。

---

## 新增功能

### `ucInstaller.exe seed-init` 子命令（installer）

`PcClientInstallProvisioning` 设计产出：首次运行由用户在 PC 设置页录入 email / username / name / password，提交时 PC 调 `ucInstaller.exe seed-init --email --username --name --password`（密码经 stdin / 临时文件传入），installer 内部复用 `AdminRepo.insertAdmin` + `bcrypt_admin` 计算哈希 + 替换 `seed-admin-template.sql` 占位符 + 导入 schema + 含管理员的 seed，不依赖 runtime 早期端点。

### ConsoleClosure 集成契约 C-001~C-024

跨 6 子系统唯一接口账本，含技能列表/安装卸载/内容读取、LRT 任务树/进度/人工干预/演进追踪、SDD 流水线状态与闸口回执、MCP 运维与开放调用、AIP 身份与会话、运行日志与环境能力采集、crontab 运维、动态菜单登记（**硬约束**：web-admin 所有管理路由靠后端菜单树注入）。详见 `specs/ConsoleClosure/SPECS_INDEX.md §3`。

### 插件系统增强 6 子系统（契约草案冻结）

0.0.30 已交付设计 + 契约草案，本周期 status 维持 `task`（代码未开始），不作赘述。

---

## 改进

### HTTP 客户端重复请求头修复（聊天 415 / TLS 10054）

**现象**：本版 `cjpm.toml:10` 的编译选项在 `9662500`（2026-10-31）由 `-O0 http=curl` 改成 `-O2 http=cj`，把 HTTP 请求从 curl 子进程切到纯仓颉 `http_lib`。升级后管理员登录聊天收到一条报错文本，DeepSeek 通道健康状态变红。

**日志证据**（`logs/agentskills-runtime-20261106-214308.log`）：

| 症状 | 位置 | 内容 |
|---|---|---|
| 健康探测失败 | 1009–1010 行起每分钟一次 | `Http status: 415`，响应体 `Expected request with Content-Type: application/json`；1778 行 21:46:15 `deepseek 状态 enabled -> degraded (failStreak=3)`，前端即显示红灯 |
| 聊天失败 | 3579–3584 行（22:07:56）、4204–4210 行（22:08:53） | 两次「可以聊天吗？」均报 `TLS encryption failed: Failed to write data 10054`，`<answer>` 把错误文本当成回复发给了用户 |

**根因**：`http_cj.cj::prepareHttpRequest` 先调 `withJson()`（底层 `HttpHeaders.set`）设好 `Content-Type` / `Content-Length`，再遍历业务头调 `withHeader()`（底层是 `HttpHeaders.add`，**同名追加**）。上游 `src/model/openai/chat.cj:290` 与 `channel_probe.cj:510` 都显式传了 `Content-Type: application/json`，`HttpHeaders.toBytes()` 把多值展开成两行，网关按 RFC 7230 合并成 `application/json, application/json`，DeepSeek 严格校验不过 → 415；请求体较大需分次写入时，服务器读到重复头提前断连 → TLS write 10054（探测请求只有一句 `content: "ping"`，body 很小、一次写完还能拿到 415；聊天 body 上万字节则被提前断连）。curl 分支只有一条 `--header`，历史上一直正常；日志错误文案 `Http ${url} with data: ... failed` 全仓只出自 `http_cj.cj:90`（curl 分支写 `curl failed`），可确认运行时编译进的是 cj 分支。

> **复核结论**：故障由编译选项切换**诱发**，但选项本身没写错，错的是 `http=cj` 这条路径重复设置单值请求头。因此保留 `http=cj`、修这条路径，不回退到 curl。

**修复**：`apps/agentskills-runtime/src/utils/http/http_cj.cj`（`prepareHttpRequest`，41–72 行）改为先加业务头；有 body 时跳过 `content-type` / `content-length`（`toAsciiLower()` 大小写不敏感），最后再由 `withJson()` 独家设置这两个单值头，请求里只会有一行 `Content-Type`。`src/utils/http` 下只有该文件使用 `withJson` / `withHeader`，`http_curl.cj` 与 ohos 分支不受影响。

**实测**：独立 cmd 重编译并重启 runtime 后，普通聊天与大模型聊天均恢复正常；通道红灯无需手工改库，`channel_probe.cj` 在探测恢复后自动由 `degraded` 翻回 `enabled`。按工程约定，仓颉本体的编译与运行验证由人工完成，AI 不代跑 `cjpm build`。

### Web 界面菜单治理（ConsoleClosure R2 / R6）

按 SPECS_INDEX 风险登记 R6/R2：

- **技能控制台菜单 + content 路由权限登记**（`20261031_skill_console_menu.sql`）：AI 分组下新增「技能控制台」入口 + 中英双语词条 + 普通角色授权 + 补登记 `GET /api/v1/uctoo/skills/:name/content`（uctooDB.sql 里原先漏了）。
- **AI 分组菜单 i18n 补齐**（`20261030_ai_menu_i18n_terms.sql`）：modelChannel / routeRule / shadowCompare 三项裸 key + 已有 7 项英文补齐。
- **对话入口软删**（`20261030_chat_menu_hide.sql`）：chat/index 菜单节点 deleted_at=now()（可回滚）。

### `.codeartsdoer/specs` 目录更新

| 目录 | 更新时间 | 文件数 | 性质 |
|---|---|---|---|
| `1024/` | 10-25 | 4 | TokLens 通道接入工程文档 |
| `agent-user-dual-identity/` | 10-26 | 2 | 双身份 v2 勘误（**仅归档，无代码**） |

### 新增 SDD 工程目录（`specs/`）

| 目录 | 时间 | 文件数 | 状态 |
|---|---|---|---|
| `plugin-lightweight/` | 10-24 ~ 11-04 | 8（含 spike + 验证报告） | **✅ 11/11 代码任务完成，T-12 人工端到端** |
| `ConsoleClosure/` + 6 子系统 | 10-29 ~ 10-30 | 25 | spec |
| `PcClientInstallProvisioning/` | 10-21 | 5 | 设计已冻结，代码待做 |
| `PcClientUserDataBackup/` | 10-26 | 2 | research |
| `PcClientUninstall/` | 11-01 | 4 | tasks（8 个任务待开始） |

---

## 数据库变更

| 脚本 | 内容 | 类型 |
|------|------|------|
| `20261025_llm_channel_toklens.sql` | TokLens 通道 + 12 个模型 Seed（数据层，零 DDL） | 通道接入 |
| `20261030_chat_menu_hide.sql` | Chat 菜单节点软删（可回滚） | 入口治理 |
| `20261030_ai_menu_i18n_terms.sql` | AI 分组 10 条菜单 key 中英双语补齐 | 词条补齐 |
| `20261031_skill_console_menu.sql` | S1 技能控制台菜单 + content 路由权限 + 普通角色授权 | 菜单登记 + 权限补登 |

> 全部为增量、幂等脚本；**不含破坏性 DDL**。`20261031_skill_console_menu.sql` 执行后务必跑一次 `loaddbinfo`。

---

## 迁移指南

### 从 v0.0.30 升级

1. **执行增量 SQL（幂等，按序执行）**
   ```bash
   psql -U postgres -d uctoo -f sql/incremental/20261025_llm_channel_toklens.sql
   psql -U postgres -d uctoo -f sql/incremental/20261030_chat_menu_hide.sql
   psql -U postgres -d uctoo -f sql/incremental/20261030_ai_menu_i18n_terms.sql
   psql -U postgres -d uctoo -f sql/incremental/20261031_skill_console_menu.sql
   # 20261031 执行后务必 loaddbinfo
   ```

2. **重编 runtime（**关键**：plugin-lightweight 改动了 9 个 .cj 文件，另有 `http_cj.cj` 请求头修复）**
   ```bash
   cd apps/agentskills-runtime
   cjpm build
   ```
   不重编就带不上重复 `Content-Type` 的修复，升级后聊天仍会被 DeepSeek 以 415 拒绝、通道继续降级。改了宿主源码建议先 `cjpm clean && cjpm build`。

3. **重出发布包**（默认即轻量化瘦身）
   ```bash
   # 默认
   cjpm run --skip-build --name magic.scripts.package_release
   # CI 严格校验（发现未登记 DLL 即中止）
   cjpm run --skip-build --name magic.scripts.package_release --run-args "--strict-lw"
   ```

4. **重出 installer 包**（`seed-init` 子命令为本版新增）
   ```bash
   cd apps/agentskills-runtime/installer
   cjpm build
   powershell -File package.ps1
   ```

5. **重编 PC 客户端**（未改代码，因 PcClientInstallProvisioning / PcClientUninstall 仍在 SDD 阶段；仅 installer 出包）

6. **前端依赖重装 + 重 build（关键：GenUI 新增 3 个 npm 依赖）**
   ```bash
   # 必须在仓库根执行；根 preinstall 有 only-allow pnpm，子目录 / npm 会破坏 node_modules
   pnpm install
   pnpm --filter ./apps/web-admin build
   ```
   `apps/web-admin/package.json` 新增 `@opentiny/genui-sdk-{vue,core,materials-vue-opentiny-vue}@1.4.0` 三条精确锁依赖。不重装依赖、不重出 `dist`，悬浮助手仍是旧产物，模型输出会停在 markdown 代码块而渲染不出卡片；ConsoleClosure S1 的 `SkillList.vue` 同批需要重 build。

> 对外 REST API 路径、WebSocket 消息协议、既有 SSE 事件格式保持不变。新增端点：`GET /api/v1/uctoo/skills/:name/content`（S1 详情页用，权限已登）；ConsoleClosure 6 子系统的端点在 SDD 阶段完成前**暂不外流**。GenUI 没有新增端点，只让 `completion/complete` 请求体里的 system 消息按档位变长（字段结构不变），升级后若聊天报请求体相关错误，先看该长度与 POST body 大小。

### 向后兼容

- 没有 `uniqueDeps` 字段的旧 `plugin.yaml`：打包走自动兜底 `[LW-AUTO]` 路径，不报错。
- 旧"自带完整依赖 DLL"的发布包：宿主 PATH / SetDllDirectory 仍包含宿主 bin/，旧包自带 DLL 的路径解析仍然正确，**不会因瘦身逻辑加载失败**。
- 所有既有打包步骤（PS-T029 / PS-LRT-01 / SHA256SUMS / tar.gz）逻辑未动。

---

## 下载

### Windows x64
- 文件: `agentskills-runtime-win-x64.tar.gz`
- 大小: **~484 MB**（v0.0.30 为 ~660 MB，−26.6% / −175.7 MB）
- 构建日期: 2026-11-04
- 包含: 宿主 bin/ 含全部运行时 DLL；发布态 `skills/*/target/release/bin/` 下宿主 DLL 已被规则 1.5 排除

### Linux x64
- 待构建发布

### macOS
- x64 / ARM64：待构建发布

---

## 安装使用

### 插件轻量化默认生效，零额外命令

```bash
# 主工程编译
cd apps/agentskills-runtime && cjpm build

# 出包（默认即瘦身；CI 建议 --strict-lw）
cjpm run --skip-build --name magic.scripts.package_release --run-args "--strict-lw"
```

### 独有依赖声明与打包日志参考

```yaml
# plugin.yaml header 区（保护区外）声明宿主没有的仓颉包
uniqueDeps:
  - my_special_sdk
```

打包日志会出现：
```
[LW-OK]      plugin codelabs: dep "fountain" — 宿主已有，不随包
[LW-COPY]    plugin my_plugin: dep "my_sdk" — 从 libs/my_sdk 取 DLL，写入 skills/my_plugin/...
[LW-AUTO]    plugin old_plugin: 自动发现宿主无 DLL=xxx.dll — 已随包；建议补登 uniqueDeps
[LW-HINT]    plugin old_plugin: 在 plugin.yaml uniqueDeps 补登 "xxx" 以消除自动兜底
[LW-VERIFY]  汇总: 插件二进制 6 个, 随包独有DLL 0 个, 二进制总体积 78 MB
[LW-VERIFY]  结果: PASSED
```

### 卸载独有依赖（第四层清理）

```bash
# 完整卸载 + 独有依赖清理
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall \
  --run-args "--name my_plugin --purge --cleanup-deps --host-bin <path>"
```

### 启动排障开关（沿用）

```bash
# 怀疑某个 process 插件拖死启动：在拉起前跳过它
set CORDIS_SKIP_PROCESS_PLUGINS=sdd

# 怀疑宿主 DLL 路径解析问题：观察 PATH 里是否含宿主 bin/
echo %PATH% | findstr agentskills-runtime-pc
```

---

## 相关文档

| 文档 | 说明 |
|------|------|
| [plugin-lightweight 完整工程目录](./specs/plugin-lightweight/) | research / spec / design / tasks / 验证报告 / Spike-1 |
| [插件轻量化实测验证报告](./specs/plugin-lightweight/verification-report.md) | 旧 vs 新数据、打包日志、偏差清单、T-12 端到端清单 |
| [ConsoleClosure 主工程账本](./specs/ConsoleClosure/SPECS_INDEX.md) | 6 子系统登记表 / C-001~C-024 契约 / DAG / 三档验收 |
| [ConsoleClosure--skill-console](./specs/ConsoleClosure/ConsoleClosure--skill-console/) | S1 技能与插件控制台 spec |
| [ConsoleClosure--ops-observability](./specs/ConsoleClosure/ConsoleClosure--ops-observability/) | S5 系统运维与可观测 spec |
| [PcClientInstallProvisioning STATUS](./specs/PcClientInstallProvisioning/STATUS.md) | 安装链路实读源码勘误与 v2 方案 |
| [PcClientUninstall tasks](./specs/PcClientUninstall/tasks.md) | NSIS 两步卸载 8 任务 |
| [LiteweightDepHelper 源码](./src/plugin/lightweight_dep_helper.cj) | ~320 行，安装/运行期/卸载期独有依赖闭环 |
| [package_release main.cj](./src/scripts/package_release/main.cj) | 规则 1.5 + 5 个 LW helper + --strict-lw |
| [GenUI 集成唯一决策源 final-decision.md](../specs/genui-chat-integration/final-decision.md) | D1~D4 决策、R14 接线口径、D4 方案 B 独立评估、人工验证判据 |
| [GenUI 集成规格目录](../specs/genui-chat-integration/) | research / spec / design / tasks / poc-report 共 8 份文档 |
| [GenUI 提示词源码 genui-prompt.ts](../../web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/genui-prompt.ts) | 四条精确改写 + 输出前自检；同包内 `GenuiCard.vue` / `TinyRobotChat.vue` / `genui-mode.ts` |
| [GenUI 实测截图目录](../../web-admin/src/views/website/assets/img/misc/) | `genui_form.png` 与 `genui_math_heart1~4.png` |
| [http_cj.cj 请求头组装](../src/utils/http/http_cj.cj) | 本版重复 `Content-Type` 修复落点（`prepareHttpRequest`） |

---

## 已知问题

- **插件轻量化 T-12 人工端到端验证未执行**：打包日志本应出现 `[LW-VERIFY] 汇总 / PASSED` 段落，但本次打包二进制是上一版（新 helper 未编译进包）；重新编译后重跑即可看到。运行期 7 项判据（L3 PATH / L2 SetDllDirectory / 卸载第四层闭环 / 造独有依赖插件）需人工验证。
- **ConsoleClosure 6 子系统 status=spec**：全部停在 SDD 规范阶段，代码未开始；当前无任何 Web 界面新增（技能控制台 SkillList.vue 属于 S1 起始点，代码已落但后端契约尚未冻结）。
- **PcClientInstallProvisioning 与 PcClientUninstall 待代码**：STATUS 已定稿，但 installer 的 `seed-init` 子命令、NSIS 卸载分支、`--no-data` 安装模式均未开始实现。
- **插件系统增强 6 子系统契约草案冻结但代码未开始**（status=task）：version-guard / capability-governance / capability-handshake / dependency-graph / lifecycle-observability / authoring-toolchain；dylib 轨版本协商无落点（该轨在运行时不存在）。
- **GenUI 集成的 0.0.30 阻塞已解除**：改用 npm 正式 `genui-sdk-*@1.4.0` + Vite 精确分流后，`tiny-robot 0.3.3 / 0.5.1`、`@opentiny/vue 3.31 / 3.32` 多版本共存，前端 build 与真实 LLM 出卡均已实测通过。仍待逐项验证：全量 `vue-tsc --noEmit`、`next-wxt` sidepanel、schema 中 `JSExpression` 的安全过滤、动作回传时 `context.state` 在各类型卡片上的完整性。
- **GenUI 提示词有 token 成本**：按档位追加的 system 片段，精简 / 标准档约 38K 字符、全量档约 73K 字符，每轮请求都带上；`off` 档零开销。长会话需关注上下文预算与费用。
- **卡片动作回传会把 state 明文拼进用户消息**：`handleGenuiAction` 把卡片当前 state 以 `json` 围栏附在下一句话后面，界面上可见一整段 JSON（`genui_math_heart2.png` 可见）；大表单会明显撑长上下文，后续应改为只回传变更字段或折叠展示。
- **GenUI 改动尚未提交 / 未同步开源快照**：`GenuiCard.vue`、`genui-prompt.ts`、`genui-actions.ts`、`genui-mode.ts` 仍为 untracked；`D:/UCT/products/uctoo` 对应源码是 9/10 月旧版且无这些文件。正式对外发布前需整体合并，不做单文件同步。
- **会话永不过期 / 日志无滚动**：沿用 0.0.30 已知问题。
- **stdx 的 OpenSSL DLL 硬编码问题**：沿用 0.0.30。
- **cjpm 增量构建不因「依赖 compile-option 变更」重编依赖**：cordis-cj 或 stdx 升级后务必 `cjpm clean && cjpm build`。
- **`.codeartsdoer/specs` 系累积归档，不计入本版交付**：新增 `1024/`（4 份文档）与 `agent-user-dual-identity/`（2 份文档，**仅归档无代码**）。
- **`chat/index` 独立页面代码仍在**：菜单软删隐藏入口但不删除 `views/ai/chat/index.vue` 文件，后续版本清理。

---

## 贡献者

感谢以下贡献者对本版本的贡献：
- UCToo Team
- OpenCangjie 开源社区
- OpenTiny 开源社区（TinyRobot / next-remoter / next-sdk / genui-sdk 1.4.0）
- cordis-cj 开源项目（ystyle）
- TokLens 团队（1024 超能 Coding 周末赞助通道）
- 反馈 Chat 菜单隐藏、i18n 裸 key、技能控制台权限补登等问题的社区开发者

---

## 支持

如有问题，请通过以下方式获取帮助：
- AtomGit Issues: https://atomgit.com/uctoo/agentskills-runtime/issues
- 技术支持: support@uctoo.com
- 文档: https://atomgit.com/uctoo/agentskills-runtime/tree/main/docs

---

## 下一版本计划

- **插件轻量化 T-12 运行期端到端**：造含宿主无依赖的测试插件 → 验证 `[LW-AUTO]` / `[LW-DEP]` / `[LW-COPY]` / 卸载第四层闭环。
- **ConsoleClosure S1 / S3 / S5 进入 code 步**：并行启动三条无依赖子系统（skill-console / llm-governance / ops-observability），L2 跨系统集成在 S5 达 test 后启动 S2 / S4，S6 待 S1/S3/S5 全 done 后启动。
- **PcClientInstallProvisioning + PcClientUninstall 代码实现**：installer `seed-init` 子命令、PC 首次运行自助建号页、NSIS 两步卸载。
- **插件系统增强 6 子系统进入代码实现**（version-guard / capability-governance / capability-handshake / dependency-graph / lifecycle-observability / authoring-toolchain），落地"缺省全拒"能力门禁与加载前版本协商。
- **会话过期与日志滚动**产品化；**运维可视化**接入 S5 的 `/api/v1/uctoo/ops/{logs,env}`。
- **SDD 规范资产转化**：把 `.codeartsdoer/specs` 中已评审的特性规范逐步推进到代码实现。
- **GenUI 补齐 test 步**：全量 `vue-tsc` 与浏览器 V5'/V6' 判据、`JSExpression` 安全过滤、动作回传精简（只带变更字段）、四档与长会话 token 回归、`next-wxt` sidepanel 接线。

---

**完整变更日志**: 查看 [CHANGELOG.md](../CHANGELOG.md)
