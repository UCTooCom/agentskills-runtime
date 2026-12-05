# AgentSkills-runtime ：AI驱动开发框架

![License](https://img.shields.io/badge/license-MIT-blue.svg)

![Version](https://img.shields.io/badge/version-0.0.31-blue.svg)

![Cangjie](https://img.shields.io/badge/language-Cangjie-orange.svg)

## 项目简介

AgentSkills-runtime 是一个采用仓颉编程语言实现的AI驱动开发框架。它是对MCP、WebMCP、AgentSkills、智能体互联国家标准GB/Z 185-2026等开放标准的国产技术栈实现，提供了安全、高效的 AI 智能体运行环境。同时提供了多语言SDK适配各种技术栈。旨在为千行百业+AI提供更加坚实的开源基础设施。开源项目地址：<https://atomgit.com/uctoo/agentskills-runtime> 和 <https://github.com/UCTooCom/agentskills-runtime> 。配套的AIAgent Dashboard开源项目 <https://atomgit.com/UCToo/web-admin>

### 产品截图

<table>  
  <tr>  
    <td align="center"><b>AI Builder 组织任务管理</b></td>  
    <td align="center"><b>开发者需求对接</b></td>  
  </tr>  
  <tr>  
    <td><img src="./docs/assets/aibuilder.png" alt="AI Builder" width="480"/></td>  
    <td><img src="./docs/assets/tasks.png" alt="Tasks" width="480"/></td>  
  </tr>  
  <tr>  
    <td align="center"><b>组织管理</b></td>  
    <td align="center"><b>Token 用量仪表盘</b></td>  
  </tr>  
  <tr>  
    <td><img src="./docs/assets/org.png" alt="Organization" width="480"/></td>  
    <td><img src="./docs/assets/tokenDashboard.png" alt="Token Dashboard" width="480"/></td>  
  </tr>  
  <tr>  
    <td align="center" colspan="2"><b>智能投研助理 Demo 演示</b></td>  
  </tr>  
  <tr>  
    <td align="center" colspan="2"><img src="./public/demo.gif" alt="智能投研助理 Demo 演示" width="480"/></td>  
  </tr>  
</table>

### PC 端桌面客户端——最快上手方式

对绝大多数只想"用起来"的用户，**最快的方式是安装 PC 端桌面客户端**，无需克隆源码、配置仓颉工具链或手动建库。桌面客户端把仓颉语言实现的 runtime 内核、内嵌 PostgreSQL、以及 web-admin 管理前端打包成一个"安装即用"的整体。

- **开源地址**：<https://atomgit.com/UCToo/agentskills-runtime-pc>











- **技术栈**：Electron 42 + Vue 3 + Vite 8
- **当前版本**：0.1.0 · **应用 ID**：`com.uctoo.agentskills-runtime-pc` · **产品名**：AgentSkills-runtime
- **客户端职责**：首次启动自动解压 runtime、初始化 PostgreSQL、生成 `.env` 配置；随后自动拉起 PostgreSQL → runtime → web-admin 服务链，进入 AI Builder 首页即可使用
- **附加能力**：注册 `agentskills://` 自定义协议、支持开机自启与系统托盘、内置 electron-updater 自动更新

**操作步骤**：

1. 前往发布页下载对应平台安装包：<https://atomgit.com/UCToo/agentskills-runtime-pc/releases>
2. Windows 用户双击 `AgentSkills Runtime-Windows-<version>-Installer.exe` 走标准安装向导，或下载 `...-Portable.exe` 免安装便携版
3. macOS 用户下载 `AgentSkills Runtime-Mac-<version>-Installer.dmg`
4. Linux 用户下载 `AgentSkills Runtime-Linux-<version>.AppImage`
5. 安装完成后启动应用，首次运行会自动完成环境初始化，随后进入 AI Builder 首页即可使用

> 自动更新地址：`https://atomgit.com/UCToo/agentskills-runtime-pc/releases/download/<version>/`，客户端内置 electron-updater，新版本发布后会自动提示升级。

如果你希望直接从源码运行 runtime 内核（例如服务器部署或二次开发），请继续阅读下方的「概述」与「快速开始」章节。

## 概述

AgentSkills-runtime 是一个全面的框架，用于构建和执行 AI 智能体技能。它为遵循 agentskills 标准的 AI 智能体工具提供了安全、便携和智能的运行时环境。该框架基于仓颉编程语言构建，并融合了UCToo项目架构的先进特性。

该框架包括：

- 对 agentskills 标准的支持，包括 SKILL.md 文件的加载和验证
- DSL 支持，包含 `@skill`、`@tool` 和 `@agent` 宏
- 清晰的关注点分离的整洁架构（领域层、应用层、基础设施层）
- MCP（Model Context Protocol）支持，用于与 AI 智能体集成
- 技能到工具的适配器，实现技能与工具的兼容性
- 从可配置目录进行渐进式技能加载
- 基于 WASM 的安全沙箱，用于安全的技能执行
- 具有混合密集+稀疏搜索能力的高级 RAG 搜索
- 多格式技能支持（WASM 组件和 SKILL.md 文件）

## 🎯 项目愿景

打造国产自主可控的 AI 智能体技能运行时，推动 Agent Skills 标准在AI生态中的落地应用，构建开放、安全、高效的 AI 原生应用基础设施。旨在让 AgentSkills 能够在任何地方运行。

## 落地案例与价值说明书 (Business Case & Value Proposition)

### AgenticSoftwareFactoryHackathon黑客松提交

**最终提交清单：**

- 赛事：ArcBench Agentic Software Factory Hackathon（智能体软件工厂黑客松）
- 参赛队伍：UCTooCom
- 作品名称：基于 AgentSkills-runtime 的智能体软件工厂（Agentic Software Factory）
- 作品描述：以全栈自研的 AgentSkills-runtime（仓颉语言 + Fountain ORM + PostgreSQL）为后端、`apps/web-admin`（Vue 3 + Vite + pinia-orm + OpenTiny）为前端，构建智能体软件工厂系统，将大型需求编译为两个可靠的业务应用：GitHub 风格的软件工程协作平台（`skills/github` 插件，10 张表：repository/branch/commit/repository_file/issue_comment/milestone/label/pull_request/pr_review/branch_protection）和 Google Sheets 风格的在线电子表格工作台（`skills/sheets` 插件，5 张表：workbook/worksheet/cell/validation_rule/pivot_table），实现需求拆解、模块委派、全流程可验证的核心价值。两个业务模块均遵循 SDD 铁律「二次开发底座优先」，通过 `loaddbinfo → plugingen（L3 进程隔离轨插件）→ crudweb` 确定性工具链生成，插件能力以 Service + Skill + Route 三维一体提供，并配套 web-admin 数据库管理界面。
- 项目图片：`apps/agentskills-runtime/.codeartsdoer/specs/AgenticSoftwareFactoryHackathon/asfh1.png`、`asfh2.png`
- 代码仓库（设置 Topic 为 `#agentic-software-factory`）：
  1. 智能体运行时框架 <https://atomgit.com/UCToo/agentskills-runtime>
  2. 黑客松规范驱动开发文档 `apps/agentskills-runtime/.codeartsdoer/specs/AgenticSoftwareFactoryHackathon`
  3. GitHub 协作平台插件 `apps/agentskills-runtime/skills/github`
  4. 电子表格工作台插件 `apps/agentskills-runtime/skills/sheets`
  5. 可视化管理前端 <https://atomgit.com/UCToo/web-admin>
- 项目文档（需求规格说明书：组件定位、领域术语、角色边界、DFX 约束、核心能力、数据模型等）：`apps/agentskills-runtime/.codeartsdoer/specs/AgenticSoftwareFactoryHackathon/spec.md`
- 作品演示视频：官网 <https://www.uctoo.com> 可直接观看产品介绍视频
- 可直接体验项目的链接（可选）：<https://demo.uctoo.com>

> **参赛作品**：金融行业应用 Agent 黑客松（2026/07/27 - 2026/08/08）  
> **演示视频**：[智能投研助理 Demo 录屏](./public/demo.mp4)  
> **项目源码**：<https://atomgit.com/UCToo/agentskills-runtime>  
> **技术文档**：本 README（产品文档 + 架构设计 + 核心模块 + 性能数据）

### 4.1 落地场景

本作品面向金融行业真实业务场景，以"智能投研助理（Investment Research Assistant）"为典型落地应用，实现金融行业 Agent 核心场景"自动抓取 → 数据清洗 → 要素提取 → 研报生成 → 结果落库 → 每日投资简报"的全流程自动化：

1. **智能投研与每日投资简报**：自动抓取行情/公告/新闻等多源数据，清洗去重，提取估值、财务、事件、情绪等关键投资要素，生成结构化每日投资简报，按公司写入 `company` 表、研报内容写入 `tasks` 表，通过 aibuilder 模块可视化呈现，替代人工整理研报的低效流程。
2. **金融行业 Agent 基础设施**：AgentSkills-runtime 提供标准化的技能运行环境（SKILL.md 加载校验、WASM 沙箱、RBAC 权限、MCP/WebMCP 集成、审计日志），金融业务 Agent 可在其上快速开发与安全运行，满足信创与合规要求。
3. **金融业务系统集成**：基于仓颉语言高性能应用服务器（HTTP/HTTPS、WebSocket、SSE），Agent 与传统金融 ICT 基础设施无缝集成，打通数据抓取、分析、落库、呈现的完整闭环。

### 4.2 目标客户

| 客户类型      | 典型场景                | 价值主张                |
| --------- | ------------------- | ------------------- |
| 券商/基金投研部门 | 每日投资简报、个股分析、行业研报    | 研报生产效率提升，标准化输出      |
| 银行/保险财富管理 | 客户持仓分析、市场资讯聚合       | 投顾内容自动化，提升服务覆盖面     |
| 金融科技公司    | Agent 应用开发平台、投研数据服务 | 快速交付业务 Agent，降低开发成本 |
| 金融监管/研究机构 | 市场数据监测、舆情分析         | 数据合规留痕，审计可追溯        |
| 开发者/开源社区  | Agent 技能开发、标准实践     | 开放标准、国产自主可控技术栈      |

### 4.3 商业模式

1. **开源社区版（免费）**：AgentSkills-runtime 以 MIT 协议开源，提供完整技能运行环境与智能投研助理技能（investment-research-assistant），吸引开发者生态共建。
2. **企业私有化部署（License）**：面向金融机构提供私有化部署版本，内置 PostgreSQL、RBAC 权限体系、审计日志、国产化技术栈（仓颉 + 昇腾算力），满足金融信创与数据安全要求，按年度 License 收费。
3. **云服务订阅（SaaS）**：提供托管式 Agent 运行平台与智能投研服务订阅，按席位/调用量计费，降低中小金融机构的 AI 应用门槛。可与公有云及大模型厂商等产业链上下游合作，开源项目已支持云原生部署和多渠道大模型接入。
4. **增值服务**：行业技能定制开发、数据源接入集成、系统部署运维、培训与技术支持等专业服务收入。

### 4.4 参赛作品：智能投研助理技能（investment-research-assistant）

本次参赛核心交付物为 `skills/investment-research-assistant` 技能，实现"**自动抓取 → 数据清洗 → 要素提取 → 研报生成 → 结果落库 → 每日投资简报**"六步全流程 SOP：

| 环节      | 实现                                                            | 说明                              |
| ------- | ------------------------------------------------------------- | ------------------------------- |
| 1. 自动抓取 | `scripts/fetch_market_data.py` + `web_fetch` / `http_request` | 行情/公告/新闻/宏观多源合规数据抓取             |
| 2. 数据清洗 | `scripts/clean_market_data.py`                                | 去重、去噪、格式统一、无效数据剔除               |
| 3. 要素提取 | `scripts/extract_factors.py`                                  | 估值/财务/事件/情绪等投资要素                |
| 4. 研报生成 | 昇腾 API（AtomGit）大模型                                            | 结构化每日投资简报（含结论/看点/风险提示）          |
| 5. 结果落库 | `scripts/save_report_to_db.py`                                | 公司写入 `company` 表、研报写入 `tasks` 表 |
| 6. 简报输出 | `COMPOSITION.yaml` 声明式编排                                      | 通过 aibuilder 模块可视化呈现            |

- **输入参数**：`companies`（如 `600519,000858`）、`date`、`data_sources`、`output_dir`
- **输出产物**：`output/raw/`、`output/clean/`、`output/factors/`、`output/brief/` + 数据库落库记录
- **算力底座**：昇腾 AI（AtomGit 昇腾 API，OpenAI 兼容接口，通过 runtime `.env` 配置）

**如何使用与复现**：

```bash
# 方式一：通过 runtime 技能执行（推荐，走全流程编排）
skill run investment-research-assistant:generate-daily-brief companies="600519,000858"

# 方式二：直接运行脚本（逐步复现）
python3 scripts/fetch_market_data.py --companies "600519,000858"
python3 scripts/clean_market_data.py --input output/raw/2026-08-07.json
python3 scripts/extract_factors.py --input output/clean/2026-08-07.json
python3 scripts/save_report_to_db.py --report output/brief/2026-08-07.md
```

#### 参考资源（一次完整运行流程与产出物）

如需查阅 `investment-research-assistant` 技能一次完整运行的实际流程日志、工作产出物和 SDD 开发工程目录，请参考以下位置：

| 资源        | 路径                                             | 说明                                                                                                                |
| --------- | ---------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| 运行流程日志    | `logs/agentskills-runtime.log`                 | runtime 端完整记录技能六步 SOP 的执行链路、工具调用、大模型 reasoning 思维链事件、报错与降级过程                                                      |
| 启动日志      | `logs/runtime_start.log`                       | runtime 服务启动过程日志（含 MCP/WebMCP/SSE 监听初始化、技能加载、权限与数据库连接）                                                            |
| Web 控制台日志 | `logs/web_console.md`                          | web 端对话窗口的实际运行交互记录（含思维链动态显示、取消聊天等前端行为）                                                                            |
| 技能工作产出    | `skills/investment-research-assistant/output/` | 技能六步 SOP 的实际产出物目录：`raw/`（原始抓取 JSON）、`clean/`（清洗后 JSON）、`factors/`（要素 JSON）、`brief/`（投资简报 Markdown）、`sql/`（落库 SQL） |
| SDD 工程目录  | `.codeartsdoer/specs/fintech-agent-hackathon/` | 规范驱动开发（SDD）的完整工程文档：赛事要求、需求规格、技术设计、任务清单、迭代优化分析报告（`optimization-report.md`）与实施方案（`optimization-plan.md`）            |

> **迭代优化说明**：`optimization-report.md` 与 `optimization-plan.md` 按每一轮实测迭代追加章节（当前至 V17），完整记录每轮实测发现的根因、日志证据、修复方案与验证清单，是理解技能演进历程和复现修复过程的核心参考。

### 4.5 规范驱动开发方法论（评审指南）

本作品严格遵循**规范驱动开发（Specification-Driven Development）**&#x65B9;法论，全流程按"需求规格 → 技术设计 → 任务清单 → 编码落地 → 验证发布"的规范链路交付，全部工程文档位于 `.codeartsdoer/specs/fintech-agent-hackathon/` 目录：

| 文档           | 定位（定义什么）          | 评审重点                             |
| ------------ | ----------------- | -------------------------------- |
| `comp.md`    | 赛事要求（比赛规则 / 评审标准） | 对照金融场景、必须能跑、解决真问题三个硬性要求          |
| `spec.md`    | 需求规格（做什么）         | 功能范围、六步 SOP、合规与安全边界              |
| `design.md`  | 技术设计（怎么做）         | 总体架构图、技术选型、数据流设计                 |
| `tasks.md`   | 编码任务清单（按什么顺序做）    | 阶段划分与完成状态（Phase 0-5）             |
| `publish.md` | 提交要求（交付什么）        | 交付件清单（可运行代码 + 录屏 + 技术文档 + 商业化说明） |

**评审建议**：评委可先阅读 `comp.md` 对照赛事要求，再按 `spec.md → design.md → tasks.md` 顺序查阅工程文档理解设计链路；实际运行验证请参考 4.4 节"如何使用与复现"步骤，重点考察作品是否满足"金融场景、必须能跑、解决真问题"三个硬性要求，以及是否运行在昇腾 AI 算力底座之上。

### 4.6 演示视频

<https://atomgit.com/UCToo/agentskills-runtime/blob/main/public/demo.mp4>

> 也可[下载演示视频](./public/demo.mp4)本地观看。

## 架构设计

该实现遵循整洁架构原则，采用三层架构设计，具有清晰的关注点分离：

### 三层架构

- **Controller 层（表示层）**：处理 HTTP 请求和响应，管理 API 端点
- **Service 层（应用层）**：业务逻辑处理，协调用例（SkillManagementService、AgentSkillsService 等）
- **Repository 层（基础设施层）**：数据访问和外部资源管理（数据库、文件系统等）

### 核心模块

- **magic.app**：主应用模块，提供完整的 API 服务
- **magic.core**：核心领域模型和业务逻辑
- **magic.skill**：技能管理和执行引擎
- **magic.model**：AI 模型集成和管理

### 技术栈

- **HTTP 框架**：自定义 HTTP 框架（封装 stdx.net.http），支持中间件
- **ORM 框架**：Fountain ORM（f_orm），支持多种数据库
- **认证**：JWT 认证（jwt4cj）
- **日志**：结构化日志（logcj）
- **字符编码**：多语言支持（charset4cj）

## 功能特性

### 智能体互联国家标准（GB/Z 185-2026）支持

AgentSkills-runtime 已实现对《人工智能 智能体互联》国家标准（GB/Z 185.1~185.7-2026）的支持，采用**双模式分层架构**：

- **本地模式（Local Mode）**：面向同一系统内 Agent 间协作场景，复用现有 uctoo_user + RBAC 体系进行身份管理，复用 agent_messages + agent_tasks 进行消息传递，扩展国标数据模型（ACS 描述格式、交互消息/任务/会话结构）。系统默认运行在本地模式。
- **互联模式（Interconnection Mode）**：面向需要与外部系统智能体互联的场景，在本地模式基础上完整实现 GB/Z 185.2~185.7 能力，对接 ACPs 注册服务、CA 服务、发现服务、MQ 服务，叠加 AIC 身份码、CAI 凭证、mTLS 认证等分布式能力。互联模式是本地模式的超集。

#### 核心能力

| 国标部分       | 能力               | 本地模式                         | 互联模式                         |
| ---------- | ---------------- | ---------------------------- | ---------------------------- |
| GB/Z 185.2 | 智能体身份管理（AIC/CAI） | uctoo_user + RBAC            | ACPs 注册服务 + AIC + CAI + mTLS |
| GB/Z 185.3 | 智能体可信注册（ATR）     | 本地自动创建                       | ACPs 注册服务完整流程                |
| GB/Z 185.4 | 智能体能力描述（ACS）     | agents + agent_skills 表扩展    | 同步到 ACPs 注册/发现服务             |
| GB/Z 185.5 | 智能体发现（ADP）       | 本地 agents 表查询                | ACPs 发现服务跨系统发现               |
| GB/Z 185.6 | 智能体交互协议（AIP）     | agent_messages + agent_tasks | MQ 消息分发 + mTLS 认证            |
| GB/Z 185.7 | 工具调用             | 复用 MCP 工具体系                  | 复用 MCP 工具体系                  |


#### 数据库扩展

agents 表新增 AIP 相关字段：

| 字段                     | 类型           | 说明                                 |
| ---------------------- | ------------ | ---------------------------------- |
| `aic`                  | varchar(128) | 智能体身份码(AIC)，符合GB/Z 185.2 OID格式     |
| `identity_status`      | varchar(20)  | AIP身份状态：none/active/locked/revoked |
| `aip_registered_at`    | timestamptz  | AIP身份注册时间                          |
| `capabilities`         | jsonb        | 辅助功能描述(ACS)，符合GB/Z 185.4           |
| `default_input_types`  | jsonb        | 默认输入类型(ACS)，符合GB/Z 185.4           |
| `default_output_types` | jsonb        | 默认输出类型(ACS)，符合GB/Z 185.4           |
| `discoverable`         | bool         | 是否允许被智能体发现，符合GB/Z 185.5            |

#### AGENTS.md 格式扩展

AGENTS.md 的 YAML frontmatter 已扩展支持 AIP 字段：

```yaml
---
name: MainAgent
agent_type: main
description: 主 Agent 描述
identity_status: none          # AIP身份状态
discoverable: true             # 是否允许被发现
capabilities: []               # 辅助功能描述(ACS)
default_input_types: []        # 默认输入类型
default_output_types: []       # 默认输出类型
---
```

#### MQ 消息分发适配器

互联模式下通过 AcpsMqAdapter 实现 GB/Z 185.6 群组交互消息的可靠分发，基于 activemq4cj（仓颉 ActiveMQ SDK，JMS 2.0 规范实现）封装，支持：

- 点对点和发布/订阅双模式消息通道
- 持久订阅与事务消息
- Failover 自动重连
- TLS 加密连接
- MQ 鉴权服务 ACL 校验

> 详细设计文档参见 `.codeartsdoer/specs/aip-implementation/` 和 `.codeartsdoer/specs/aip-mq-adapter/`。

### AgentSkills 标准支持

- 根据 agentskills 规范从 SKILL.md 文件加载技能
- 带验证的 YAML 前置元数据解析
- 用于技能指令的 Markdown 正文处理
- 外部资源访问（scripts/、references/、assets/）

### DSL 支持

- `@skill` 宏用于声明式技能定义
- `@tool` 宏用于工具定义
- `@agent` 宏用于智能体定义

### 安全性

- 基于 WASM 的安全沙箱，支持组件模型
- 基于能力的访问控制（文件系统、网络等）
- 资源配额和执行限制
- 执行上下文隔离

### 搜索与发现

- 具有混合密集+稀疏搜索的高级 RAG 搜索（向量嵌入 + BM25 与 RRF 融合）
- 交叉编码器重排序以提高精度
- 带意图分类和实体提取的查询理解
- 用于令牌高效输出的上下文压缩

### 多格式技能支持

- 支持组件模型的 WASM 组件执行
- 遵循 agentskills 标准的 SKILL.md 文件解析和执行
- 格式无关的技能接口
- 动态格式检测和验证

### MCP 集成

- 从技能清单动态发现工具
- 与 MCP 协议的语义搜索集成
- 大型技能目录的分页支持
- 带嵌入式 Web UI 的 HTTP 流模式

### 多语言生态系统支持

- **跨语言互操作性**：支持不同编程语言编写的技能在同一运行时环境中协同工作
- **语言适配器**：为不同编程语言提供标准化的技能接口适配器
- **统一 API 层**：抽象底层实现细节，提供一致的编程接口
- **依赖管理**：智能处理多语言项目的依赖关系和版本冲突

### 多语言 SDK 支持

- **JavaScript/TypeScript SDK**：完整的 Node.js 和浏览器环境支持，用于 Web 应用和前端集成
- **Python SDK**：集成流行的 Python AI 和数据科学库，适用于数据分析和 AI 模型集成
- **Java SDK**：企业级应用和 Android 平台支持，适用于大型企业系统
- **Go SDK**：高性能并发处理和云原生应用支持，适用于微服务架构
- **Rust SDK**：系统级性能和内存安全保证，适用于对性能要求高的场景
- **C# SDK**：.NET 生态系统和 Windows 平台集成，适用于企业内部系统

### SDK 核心价值

- **传统系统 + AI**：为现有数字系统快速集成 AI 能力，无需重构现有架构
- **技能市场对接**：通过 SDK 轻松访问技能市场，实现能力无限扩展
- **标准化集成**：提供统一的 API 接口，简化跨语言集成复杂度
- **开箱即用**：内置运行时安装和管理功能，无需手动配置运行环境
- **跨平台支持**：同一套 API 适配不同技术栈，降低学习成本

## 内置工具 v2.0

AgentSkills-runtime v2.0 提供了完整的内置工具集,支持CLI、HTTP和内部API三种调用方式,所有工具都集成了RBAC权限体系。

### 工具分类

#### 文件系统工具 (9个)

- `file_read` - 文件读取 (敏感级别: 低)
- `file_write` - 文件写入 (敏感级别: 中)
- `file_edit` - 文件编辑 (敏感级别: 中)
- `file_delete` - 文件删除 (敏感级别: 高,需确认)
- `file_copy` - 文件复制 (敏感级别: 低)
- `file_move` - 文件移动 (敏感级别: 中)
- `file_search` - 文件搜索 (敏感级别: 低)
- `directory_list` - 目录列表 (敏感级别: 低)
- `directory_create` - 创建目录 (敏感级别: 中)

#### 网络工具 (4个)

- `http_request` - HTTP请求 (敏感级别: 中)
- `web_fetch` - 网页抓取 (敏感级别: 低)
- `firecrawl` - Firecrawl爬虫 (敏感级别: 中)
- `browser_tool` - 浏览器工具 (敏感级别: 中)

#### 技能工具 (2个)

- `skill_initializer` - 技能初始化 (敏感级别: 中)
- `skill_packager` - 技能打包 (敏感级别: 中)

#### 代码生成工具 (2个)

- `template_engine` - 模板引擎 (敏感级别: 低)
- `code_snippet_generator` - 代码片段生成 (敏感级别: 低)

#### CLI工具 (1个)

- `cli_execute` - CLI命令执行 (敏感级别: 高,需确认)

### HTTP接口

**基础路径**: `/api/v1/tools`

**接口列表**:

- `GET /api/v1/tools/list` - 获取工具列表
- `GET /api/v1/tools/:toolName/info` - 获取工具信息
- `POST /api/v1/tools/:toolName` - 调用工具

**使用示例**:

```bash
# 获取工具列表
curl -X GET https://javatoarktsapi.uctoo.com/api/v1/tools/list \
  -H "Authorization: Bearer <token>"

# 调用文件读取工具
curl -X POST https://javatoarktsapi.uctoo.com/api/v1/tools/file_read \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{"path": "./SKILL.md"}'
```

### 权限体系

所有工具调用都受RBAC权限体系保护:

- **敏感级别**: 低(1)、中(2)、高(3)
- **权限检查**: 每次调用都验证用户权限
- **审计日志**: 所有操作记录到数据库
- **二次确认**: 高敏感操作需要确认参数

详细文档: [内置工具文档](./docs/builtin-tools.md)

## 高性能应用服务器

AgentSkills-runtime 内置了高性能HTTP/HTTPS应用服务器,提供企业级的API服务能力。

### 服务器特性

- **HTTPS支持**: 内置SSL/TLS加密,支持证书配置
- **高性能路由**: 基于Trie树的高效路由匹配
- **中间件系统**: 可扩展的中间件链
- **WebSocket支持**: 实时双向通信
- **连接池**: 数据库连接池管理
- **缓存系统**: 内置缓存管理器

### 核心组件

#### HTTPServer

- 支持HTTP/HTTPS协议
- 可配置的线程池
- 请求/响应拦截器
- 静态文件服务

#### Router

- RESTful路由支持
- 路径参数提取
- 路由分组
- 中间件挂载

#### Middleware

- `DeserializeUserMiddleware` - JWT认证
- `RequirePermissionMiddleware` - 权限检查
- `CORSMiddleware` - 跨域支持
- `LoggingMiddleware` - 请求日志

### 服务配置

```ini
# .env 配置
PORT=8080
HOST=0.0.0.0
SSL_CERT=./ssl/server.crt
SSL_KEY=./ssl/server.key
DB_URL=postgresql://user:pass@host:port/db
```

### 启动服务

```bash
# 编译
cjpm build

# 启动HTTPS服务
cjpm run --skip-build --name magic.app
```

### API端点

- `GET /hello` - 健康检查
- `GET /api/v1/health` - 服务状态
- `GET /api/v1/info` - 应用信息
- `/api/v1/uctoo/*` - UCToo业务API
- `/api/v1/tools/*` - 工具管理API
- `/api/v1/skills/*` - 技能管理API

### 性能指标

- **并发连接**: 支持1000+并发连接
- **响应时间**: 平均响应时间 < 50ms
- **吞吐量**: > 10000 req/s
- **内存占用**: 基础内存 < 100MB

## 核心特性

### 🚀 高性能执行

- **高性能**:  基于仓颉编程语言的高性能运行时
- **强安全**:  WASM 沙箱安全执行环境  + 多层权限控制的安全架构
- **标准化**: 完全兼容 AgentSkills 开放标准规范

### 🔒 安全可靠

- **执行隔离**: 多层安全防护机制
- **权限控制**: 细粒度的权限管理和资源访问控制
- **审计追踪**: 完整的操作日志和安全审计机制

### 📦 标准兼容

- 完全兼容 AgentSkills 开放标准
- 支持 SKILL.md 文件格式
- 实现标准的 YAML 前置元数据规范

### 🔧 易用性

- **简单集成**: 提供简洁的 API 接口
- **丰富示例**: 多样化的使用示例和最佳实践
- **详细文档**: 完善的中英文技术文档

### 🔧 灵活扩展

- 插件化架构设计
- 支持自定义技能开发
- 丰富的 API 接口和工具集

## 快速开始

### 最简单的使用方案（推荐）

如果您想快速体验 AgentSkills-runtime 的功能，**无需下载本项目源码**，只需克隆 UCToo 项目即可：

#### 部署步骤

1. **克隆 UCToo 项目**
   ```bash
   git clone https://atomgit.com/UCToo/web-admin.git
   ```
2. **运行安装助手**
   - 双击运行 `web-admin/start-installer.bat`（Windows系统）
   - 或在命令行中执行：
     ```bash
     cd web-admin
     start-installer.bat
     ```
3. **跟随安装助手配置环境**
   - 安装助手会自动检查环境（Node.js、PostgreSQL、Redis等）
   - 配置数据库连接信息
   - 配置SSL证书（开发环境可选择自签名证书）
   - 配置大模型API Key（支持 DeepSeek、OpenAI、华为云 MaaS 等）
   - 创建管理员账号
4. **使用 web-admin 中的 JavaScript SDK**
   - 安装完成后，web-admin 已内置 AgentSkills-runtime JavaScript SDK
   - 在 web-admin 管理后台中通过安装向导或配置页面安装并启动 agentskills-runtime
5. **登录使用智能体应用**
   - 打开 web-admin 管理后台（默认地址：<http://localhost:3031）>
   - 使用创建的管理员账号登录
   - 访问 **AI 模块 -> 对话页面** 使用智能体功能
   - 使用自然语言与 AI 对话，实现对数据库的 CRUD 操作
   - 示例对话：
     - *"查询最近一周注册的用户列表"*
     - *"创建一个名为'张三'的新用户"*
     - *"统计本月订单总金额"*

#### 方案优势

- **零配置**: 无需安装仓颉编程语言环境
- **即开即用**: 一键启动安装助手，自动配置完整运行环境
- **功能完整**: 支持内置的 uctoo-api-skill 技能，实现自然语言数据库操作
- **易于扩展**: 可在 UCToo 框架基础上继续开发自定义技能
- **可视化配置**: 通过 web-admin 图形界面轻松管理 runtime 和配置

### 从源码开始（开发者）

如果您需要对 runtime 进行二次开发或贡献代码，请参考以下步骤：

#### 环境要求

- 仓颉编程语言环境 (<https://cangjie-lang.cn/>)
- 支持的操作系统: Windows/Linux/macOS
- **Windows 系统特别要求**: 需要安装 OpenSSL 库以支持 WebSocket 通信
  - 下载地址: <https://slproweb.com/products/Win32OpenSSL.html>
  - 安装时选择 "Copy OpenSSL DLLs to: The OpenSSL binaries (/bin) directory"
  - 确保 OpenSSL 的 bin 目录已添加到系统 PATH 环境变量

#### 安装

```bash
# 确保已安装仓颉编程语言环境
cjpm --version

# 克隆项目
git clone https://atomgit.com/uctoo/agentskills-runtime.git
cd agentskills-runtime
```

### 运行示例

```bash
# 构建项目（Windows 需要配置CANGJIE_HOME、CANGJIE_STDX_PATH环境变量）
cjpm build

```

### 运行 API 服务

```bash
# 在默认端口上运行 API 服务（端口由 .env 的 PORT 决定，默认 8080）。
cjpm run --skip-build --name magic.app
# 也可在命令后追加端口参数覆盖 .env 的 PORT：
cjpm run --skip-build --name magic.app 8080
```

有关运行 API 服务的详细说明，请参见 [API 服务运行指南](docs/api-service-run.md)。

### 代码生成工具（crudgen / crudweb）

AgentSkills-runtime 内置了两个代码生成工具，可从数据库表结构自动生成后端 CRUD 模块和前端 Web 页面，实现代码定义规范（CDS）特性，确保架构稳定不腐化。

> **重要提示**：必须使用 `cjpm run` 命令执行代码生成工具，不能直接运行 target 目录下的 exe 文件（会因 DLL 路径问题导致启动失败）。工作目录必须是 agentskills-runtime 项目根目录。

#### crudgen - 后端 CRUD 模块生成器

从数据库表结构自动生成仓颉后端标准模块（Model → DAO → Service → Controller → Route）。

```bash
# 生成指定表的后端 CRUD 模块
cjpm run --skip-build --name magic.app.tools.crudgen --run-args="--db <数据库名> --table <表名>"

# 示例：生成 uctoo 数据库 feedback 表的后端模块
cjpm run --skip-build --name magic.app.tools.crudgen --run-args="--db uctoo --table feedback"

# 生成指定数据库所有表的后端 CRUD 模块
cjpm run --skip-build --name magic.app.tools.crudgen --run-args="--db uctoo --all"

# 查看帮助信息
cjpm run --skip-build --name magic.app.tools.crudgen --run-args="--help"
```

**生成内容**：

- PO（持久化对象）：`src/app/po/uctoo/<table_name>PO.cj`
- Model（模型）：`src/app/models/uctoo/<TableName>.cj`
- DAO（数据访问层）：`src/app/dao/uctoo/<TableName>DAO.cj`
- Service（业务逻辑层）：`src/app/services/uctoo/<TableName>Service.cj`
- Controller（控制器层）：`src/app/controllers/uctoo/<table_name>/<TableName>Controller.cj`
- Route（路由层）：`src/app/routes/uctoo/<table_name>/<TableName>Route.cj`
- 自动更新 `AutoRouteConfig.cj` 注册路由

#### crudweb - 前端 Web 页面生成器

从数据库表结构自动生成 Vue 前端 CRUD 页面（列表、新增、编辑表单、数据表格）和 Pinia-ORM Store 模型。

```bash
# 生成指定表的前端 Web 页面
cjpm run --skip-build --name magic.app.tools.crudweb --run-args="--db <数据库名> --table <表名>"

# 示例：生成 uctoo 数据库 feedback 表的前端页面
cjpm run --skip-build --name magic.app.tools.crudweb --run-args="--db uctoo --table feedback"
cjpm run --skip-build --name magic.app.tools.crudweb --run-args="--db uctoo --table codelabs"
# 生成指定数据库所有表的前端 Web 页面
cjpm run --skip-build --name magic.app.tools.crudweb --run-args="--db uctoo --all"

# 指定输出目录（可选，默认通过 .env 中的 WEB_CRUD_OUTPUT_DIR 配置）
cjpm run --skip-build --name magic.app.tools.crudweb --run-args="--db uctoo --table <表名> --output <输出目录>"

# 查看帮助信息
cjpm run --skip-build --name magic.app.tools.crudweb --run-args="--help"
```

**生成内容**（输出到 `WEB_CRUD_OUTPUT_DIR` 配置的目录，追加 `/src/` 路径）：

- 页面入口：`views/database/<db_name>/<table_name>/index.vue`
- 新增组件：`views/database/<db_name>/<table_name>/components/add-<table_name>.vue`
- 数据表格：`views/database/<db_name>/<table_name>/components/<table_name>-table.vue`
- 编辑表单：`views/database/<db_name>/<table_name>/components/edit-form.vue`
- Store 模型：`store/models/<db_name>/<table_name>.ts`
- 自动更新 Store 的 `index.ts` 导出

**环境变量配置**（在 `.env` 文件中）：

```ini
# Web CRUD 代码输出根目录（crudweb 会自动追加 /src/ 子目录）
WEB_CRUD_OUTPUT_DIR=D:\path\to\web-admin
```

#### plugingen - 插件生成器（插件轨）

`plugingen` 是与 `crudgen` 同构的确定性生成工具，但产物落在**插件轨**而非宿主轨：它从 `db_info` 读取表结构，按"三维一体"插件目录规范生成 `skills/{name}/`（SKILL.md + plugin.yaml + scripts/cj/ 五层 CRUD + 插件入口）。新能力一律以插件形态交付，不再向 `src/app` 与 `AutoRouteConfig.cj` 追加代码。

> **crudgen vs plugingen 选型**：
>
> - **crudgen**：生成**宿主模块**到 `src/app/`，自动追加 `AutoRouteConfig.cj`——面向存量冻结的宿主本体（只减不增通道）。
> - **plugingen**：生成**插件**到 `skills/{name}/`，经 `build.cj` 的 build-sync（PS-T015）同步到 `src/plugins/{name}/` 参与编译，包名 `magic.plugins.{name}`——面向未来新插件（双轨并存的插件轨）。


```bash
# 表驱动：从 db_info 读表结构，生成五层 CRUD 插件到 skills/{name}/
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args="--name <插件名> --db <数据库名> --table <表名>"

# 示例：生成 uctoo 数据库 feedback 表的 CRUD 插件（插件名与表名相同）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args="--name feedback --db uctoo --table feedback"

# 空白骨架：仅生成 SKILL.md + plugin.yaml + 包占位 + 插件入口（跳过表结构）
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args="--name mytool --blank"

# 查看帮助信息
cjpm run --skip-build --name magic.plugin.tools.plugingen --run-args="--help"
```

**选项**：

| 选项             | 说明                               |
| -------------- | -------------------------------- |
| `--name <插件名>` | 插件唯一名（必填）。小写字母/数字/下划线，连字符自动转下划线。 |
| `--db <数据库名>`  | 表驱动模式：数据库名（读 `db_info` 表结构）。     |
| `--table <表名>` | 表驱动模式：表名。                        |
| `--blank`      | 生成空白插件骨架（跳过表结构）。                 |
| `--help`, `-h` | 显示帮助。                            |

**生成内容**（产物在 `skills/{name}/`）：

| 产物           | 路径                                                  | 说明                                          |
| ------------ | --------------------------------------------------- | ------------------------------------------- |
| 技能定义         | `skills/{name}/SKILL.md`                            | SkillEngine 资产，不编译                          |
| 插件清单         | `skills/{name}/plugin.yaml`                         | 插件静态元数据（name/version/entry/tables/routes）   |
| 包占位          | `skills/{name}/scripts/cj/pkg.cj`                   | 仓颉包声明 `package magic.plugins.{name}`        |
| PO 层         | `skills/{name}/scripts/cj/{ClassName}PO.cj`         | 持久化对象                                       |
| DAO 层        | `skills/{name}/scripts/cj/{ClassName}DAO.cj`        | 数据访问                                        |
| Service 层    | `skills/{name}/scripts/cj/{ClassName}Service.cj`    | 业务逻辑                                        |
| Controller 层 | `skills/{name}/scripts/cj/{ClassName}Controller.cj` | 控制器                                         |
| Route 层      | `skills/{name}/scripts/cj/{ClassName}Route.cj`      | 路由（`@ModuleRoute` 注解）                       |
| 插件入口         | `skills/{name}/scripts/cj/{ClassName}Plugin.cj`     | `@Plugin` 注解，`onLoad` 接线 Service→Controller |

同时自动追加宿主加载清单条目到 `config/plugins.yaml`（含 `name`/`className`/`enabled`/`order`/`routeClass`/`config`）。

**自动生成菜单权限节点**（与 crudgen 一致）：

生成代码文件后，plugingen 会自动向 `permissions` 表写入三级菜单结构，并向 `i18` 表插入多语言 title，web 管理后台据此渲染菜单：

```
database（根菜单）
└── database.{dbName}（数据库菜单）
    └── database.{dbName}.{tableName}（表菜单，component 指向 database/{dbName}/{tableName}/index）
```

- **幂等**：节点已存在则跳过；被软删除则恢复（`deleted_at = NULL`）；不存在则创建。
- **i18 多语言**：表节点插入后，按 `locale`（如 `menu.database.uctoo.feedback`）向 `i18` 表写入 title 记录。
- **菜单可见性**：生成后需在 web 管理后台为对应角色分配该菜单权限，或由管理员账号直接查看。

> 注：plugingen 仅在**表驱动模式**（`--db` + `--table`）下生成菜单权限节点；`--blank` 空白骨架模式不涉及数据库表，不生成菜单。

**后续步骤**（build-sync 自动衔接）：

1. **`cjpm build`**：`build.cj` 的 pre-build 钩子自动把 `skills/{name}/scripts/cj/` 同步到 `src/plugins/{name}/`（产物不入库，见 `.gitignore`），并扫描 `plugin.yaml` 的 `entry`/`routes` 类名生成 `src/plugins/generated_anchors.cj`（L1 反射锚点，确保静态链接保留插件类）。
2. **启动宿主**：`PluginManager` 按 `config/plugins.yaml` 加载插件，`PluginRouteScanner` 运行时反射注册路由（`@ModuleRoute` → `ClassTypeInfo.get` → `ConstructorInfo.apply` → `register(router, controller)`）。
3. **零框架改动上线**：新插件上线无需修改 `main.cj` 或 `AutoRouteConfig.cj`，build-sync 的锚点机制自动覆盖。

> **依赖校验**：build-sync 在同步前对 `plugin.yaml` 的 `dependencies` 做轻量 warn 级校验（缺失 `skills/{dep}/` 目录时打印 WARN），硬校验由运行期 `PluginLoader` 承担。


### 一切皆技能：插件系统完整指南

AgentSkills-runtime 遵循"**一切皆技能**"的设计哲学——所有新能力一律以插件形态交付，不再向 `src/app` 与 `AutoRouteConfig.cj` 追加代码。插件系统分四个阶段演进：

| 阶段        | 版本        | 晋级门槛               | 状态     |
| --------- | --------- | ------------------ | ------ |
| 一：插件框架核心  | v0.5      | 集成测试全绿，存量功能回归无损    | ✅ 完成   |
| 二：增量插件化就位 | v0.6      | 第一个真实新插件不经框架代码修改上线 | ✅ 验证通过 |
| 三：L2 动态加载 | v0.7~v0.9 | 不重编宿主装上一个新插件       | ✅ 完成   |
| 四：插件市场    | v1.0/v1.1 | 第三方可独立发布插件         | ⏳ 规划中  |

#### 插件系统架构

```
┌─────────────────────────────────────────────────────────────┐
│                    宿主（magic.app）                         │
│  ┌─────────────┐  ┌──────────────┐  ┌────────────────────┐ │
│  │PluginManager│  │PluginRoute   │  │SkillBridge         │ │
│  │ (生命周期)  │  │Scanner(路由) │  │ (技能融合)         │ │
│  └──────┬──────┘  └──────┬───────┘  └─────────┬──────────┘ │
│         │                │                     │            │
│  ┌──────▼──────┐  ┌──────▼───────┐  ┌─────────▼──────────┐ │
│  │PluginLoader │  │PluginEventBus│  │ServiceRegistry      │ │
│  │ (反射加载)  │  │ (事件总线)   │  │ (服务注册表)        │ │
│  └──────┬──────┘  └──────────────┘  └────────────────────┘ │
│         │                                                    │
│  ┌──────▼──────┐                                            │
│  │PluginDylib  │  ← L2 动态库加载（PS-T012）               │
│  │Loader       │                                            │
│  └─────────────┘                                            │
└─────────────────────────────────────────────────────────────┘
                    ↕ plugin_spi 契约
┌─────────────────────────────────────────────────────────────┐
│              插件包（magic.plugins.{name}）                  │
│  @PluginAnnotation + @ModuleRouteAnnotation                  │
│  独立 cjpm 包 → libskill_{name}.so → 闭源分发              │
└─────────────────────────────────────────────────────────────┘
```

#### 插件开发方式

**方式一：plugingen 表驱动生成（推荐）**

```bash
# 从 db_info 读表结构，生成五层 CRUD 插件到 skills/{name}/
cjpm run --skip-build --name magic.plugin.tools.plugingen \
  --run-args="--name <插件名> --db <数据库名> --table <表名>"

# 示例：生成 uctoo 数据库 feedback 表的 CRUD 插件
cjpm run --skip-build --name magic.plugin.tools.plugingen \
  --run-args="--name feedback --db uctoo --table feedback"
```

**方式二：空白骨架手工开发**

```bash
# 生成空白插件骨架（仅 SKILL.md + plugin.yaml + 包占位 + 插件入口）
cjpm run --skip-build --name magic.plugin.tools.plugingen \
  --run-args="--name mytool --blank"
```

生成后在 `skills/mytool/scripts/cj/` 下添加业务代码，经 build-sync 参与编译。

**插件三维一体结构**：

| 维度      | 产物                      | 说明                                                       |
| ------- | ----------------------- | -------------------------------------------------------- |
| Service | `{ClassName}Service.cj` | 业务逻辑，经 ServiceRegistry 类型安全轨暴露                           |
| Skill   | `SKILL.md`              | SkillEngine 资产，经 SkillBridge 自动注册                        |
| Route   | `{ClassName}Route.cj`   | `@ModuleRouteAnnotation` 声明式路由，经 PluginRouteScanner 反射注册 |

#### 插件加载机制

**L1 反射加载**（阶段一~二，存量轨）：

- `ClassTypeInfo.get(全限定名)` → `findAnnotation<PluginAnnotation>()` → `ConstructorInfo.apply` 实例化
- build-sync 同步 `skills/{name}/scripts/cj/` → `src/plugins/{name}/` 参与宿主编译
- `generated_anchors.cj` 反射锚点防 LTO 裁剪

**L2 动态库加载**（阶段三，插件轨）：

- 插件独立 cjpm 包编译为 `libskill_{name}.so`（`output-type = "dynamic"`）
- `PluginDylibLoader.loadFromDylib(libPath, pluginName)` 动态加载
- 复用 fountain `App.run()` 管线：`PackageInfo.load` → `BeanFactory.afterRegistered()` → `getList<Plugin>()`
- **不重编宿主装上一个新插件**——阶段三晋级门槛达成

#### 插件发布方式

**workspace 成员模式**（方案 A，阶段三 L2 动态库加载）：

插件作为宿主 cjpm workspace 的独立成员，编译为动态库（`output-type = "dynamic"`），宿主通过 fountain 的 `PackageInfo.load` 管线动态加载。

1. **生成插件**：`plugingen --name entity --db uctoo --table entity`
   - 自动生成 `skills/entity/cjpm.toml`（workspace 成员配置）
   - 自动追加宿主 `cjpm.toml` 的 `[workspace] members`
   - 自动追加 `config/plugins.yaml` 加载清单条目
2. **独立编译**：`cd skills/entity && cjpm build`，产出 `target/release/libskill_entity.so`
3. **分发单元**：`plugin.yaml` 是分发单元清单（含 `name`/`version`/`entry`/`dylib`/`tables`/`routes`）
4. **闭源分发**：plugin-spi 依赖最小化（仅仓颉标准库 + cangjie-stdx），插件可以动态库形式闭源分发
5. **宿主加载**：宿主侧 `config/plugins.yaml` 声明插件条目，`PluginDylibLoader` 动态加载

**独立插件目录结构**（以 entity 为例）：

```
skills/entity/
├── cjpm.toml          # workspace 成员配置（name="skill_entity"，output-type="dynamic"）
├── plugin.yaml        # 分发单元清单（含 dylib: libskill_entity.so）
├── SKILL.md           # 技能描述（SkillEngine 资产）
└── src/               # 源码目录（符合 cjpm 包结构规范，src-dir="src"）
    ├── pkg.cj         # 包占位（package skill_entity）
    ├── EntityPO.cj    # 持久化对象
    ├── EntityDAO.cj   # 数据访问
    ├── EntityService.cj    # 业务逻辑
    ├── EntityController.cj # 控制器
    ├── EntityRoute.cj      # 路由（@ModuleRouteAnnotation）
    └── EntityPlugin.cj     # 插件入口（@PluginAnnotation）
```

**宿主 cjpm.toml workspace 配置**：

```toml
[workspace]
  members = ["./skills/entity", "./skills/feedback"]
```

新插件加入：在 `members` 列表追加 `"./skills/{name}"`（plugingen 自动完成）。

#### 插件卸载方式

**pluginuninstall CLI 工具**（PS-T019/PS-T020）：

```bash
# 卸载插件（从 plugins.yaml 移除条目 + 提示运行态卸载）
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall \
  --run-args="--name entity"

# 同时删除插件目录
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall \
  --run-args="--name entity --purge"

# 指定配置文件路径
cjpm run --skip-build --name magic.plugin.tools.pluginuninstall \
  --run-args="--name entity --config ./config/plugins.yaml"
```

**卸载流程**：

1. 从 `plugins.yaml` 精确移除指定插件条目（向前回溯注释/空行，向后删除到下一个条目）
2. 提示运行态卸载（CLI 工具不直接调用 PluginManager.deactivate，需重启宿主或使用 Agent 工具 `plugin_deactivate`）
3. 可选删除插件目录（`--purge`，递归删除）

**运行态卸载**（Agent 工具）：

- `plugin_deactivate(name)` → `PluginManager.deactivate(name)`
- 卸载后五维度清理：路由清理、事件订阅清理、注册表清理、服务注销清理、isolation 验证

#### 插件系统核心组件

| 组件                 | 文件                                        | 职责                                                                          |
| ------------------ | ----------------------------------------- | --------------------------------------------------------------------------- |
| PluginManager      | `src/plugin/plugin_manager.cj`            | 插件生命周期编排器（load → onLoad → onActivate → 注册 → 技能注册）                           |
| PluginLoader       | `src/plugin/plugin_loader.cj`             | L1 反射加载器（ClassTypeInfo.get → findAnnotation → ConstructorInfo.apply）        |
| PluginDylibLoader  | `src/plugin/plugin_dylib_loader.cj`       | L2 动态库加载器（PackageInfo.load → BeanFactory.afterRegistered → getList<Plugin>） |
| PluginRouteScanner | `src/plugin/plugin_route_scanner.cj`      | 插件路由运行时注册器（双轨路由的插件轨）                                                        |
| PluginEventBus     | `libs/plugin-spi/src/plugin_event_bus.cj` | 插件协作事件总线（emit 广播 + waterfall 链式 + ConcurrentHashMap 并发控制）                   |
| ServiceRegistry    | `libs/plugin-spi/src/service_registry.cj` | 服务注册表（方案 B 完整委托 BeanFactory）                                                |
| PluginSyncBridge   | `src/plugin/plugin_sync_bridge.cj`        | 插件运行态同步桥（订阅 PluginEventBus 事件 → 回写 agent_skills 表）                          |
| plugin-spi         | `libs/plugin-spi/`                        | 插件 SPI 契约包（依赖最小化，支持独立编译为动态库）                                                |

#### plugin-spi 抽取（PS-T017 方案 B）

插件契约自 `magic.plugin` 迁入独立包 `plugin_spi`（`libs/plugin-spi/`），采用**方案 B 完整委托 + 转发模式**：

- **plugin-spi 依赖最小化**：仅依赖仓颉标准库（std.*）+ cangjie-stdx（stdx.*），不依赖 http_lib/magic.log/fountain
- **ServiceRegistry 委托 BeanFactory**：方案 B 完整委托，复用 fountain BeanFactory 的 getList<T>/getFirst<T> 泛型查找
- **PluginEventBus 优化并发控制**：ConcurrentHashMap 替代 HashMap+Mutex，复用 fountain f_concurrent 的并发模式
- **转发模式**：`src/plugin/spi_reexport.cj` 的 `public import plugin_spi.{Plugin, ...}` 让存量 `import magic.plugin.{Plugin, ...}` 的使用方零改动

**plugin-spi 包结构**：

```
libs/plugin-spi/
├── cjpm.toml          # 独立 cjpm 包配置（output-type="dynamic"）
└── src/
    ├── plugin.cj              # Plugin 接口（getName/onLoad/onActivate/onDeactivate/onUnload）
    ├── plugin_annotation.cj   # @PluginAnnotation 注解
    ├── plugin_context.cj      # PluginContext（生命周期载体 + onCleanup 清理栈）
    ├── plugin_event_bus.cj    # PluginEventBus（ConcurrentHashMap 并发控制）
    ├── service_registry.cj    # ServiceRegistry（委托 BeanFactory）
    ├── module_route_annotation.cj  # @ModuleRouteAnnotation 注解
    └── plugin_types.cj        # PluginState/PluginError/LoadResult 等类型
```

#### 插件系统验收标准

**阶段三晋级门槛达成**：

- ✅ plugin-spi 抽取（方案 B + 转发模式，依赖最小化，支持独立编译为动态库）
- ✅ L2 动态库加载原型（`PluginDylibLoader`，复用 fountain App.run() 管线）
- ✅ pluginuninstall 工具（与 plugingen 同构，YAML 条目精确移除 + 递归删除）
- ✅ build-sync 双轨（存量轨 `src/app/` + 插件轨 `skills/{name}/` → `src/plugins/{name}/`）
- ✅ plugingen 升级（模板 import 升级为 plugin_spi，生成插件与最新插件机制一致）
- ✅ 卸载回归验证（`testUninstallRegression` 5 维度 13 断言：路由/事件/注册表/服务/isolation）

**卸载回归验证五维度**（PS-T021 `testUninstallRegression`）：

1. **路由清理**：`routeClassNames()` 不再包含已卸载插件的 routeClass
2. **事件订阅清理**：`PluginEventBus.unsubscribeAll(name)` 后该插件的事件订阅全部移除
3. **注册表清理**：`registryRef().get(name)` 返回 None
4. **服务注销清理**：`services().getService<T>()` 返回 None
5. **isolation 验证**：卸载 doc-helper 不影响其他插件

#### 通用模块开发流程

按照 [uctoo-v4 模块开发规范](docs/uctoo-v4/uctoo-v4-module-development.md)，新增数据库表后的标准开发流程：

1. **执行 SQL 变更**：在数据库中执行建表或表结构变更 SQL
2. **刷新数据库信息**：通过 Web 管理后台的"数据库信息"页面点击"加载数据库信息"，或调用 API
3. **生成后端模块**：使用 crudgen 生成后端标准 CRUD 模块
4. **生成前端页面**：使用 crudweb 生成前端 Web 页面
5. **业务逻辑开发**：在 AutoCreateCode 区域之外编写自定义业务逻辑
6. **编译验证**：执行 `cjpm build` 验证编译通过

## 发布打包

### 构建发布包

AgentSkills-runtime 提供了自动化打包脚本，可以从源码构建发布包。

#### 构建步骤

```bash
# 1. 构建项目
cjpm build

# 2. 构建内置进程技能（L3 进程隔离轨）
#    每个含 plugin.yaml 且 mode: process 的技能都是独立 cjpm 包，不会随主工程一起构建。
#    漏了这一步，打包时只会打印一行
#    "[INFO] No L3 process plugin executables found" 然后跳过 —— 发布包里没有 exe，
#    安装后表现为插件拉不起来，且没有任何报错。
cd skills/long-running-task && cjpm build && cd ../..

# 3. 运行打包脚本（自动从 cjpm.toml 读取版本号）
#    默认即插件轻量化瘦身：技能目录下宿主依赖 DLL 自动排除，tar.gz 体积 -26.6%。
#    CI 上建议加 --strict-lw：若发现未登记的 DLL 即中止，避免发布缺库插件。
cjpm run --skip-build --name magic.scripts.package_release

# （可选）严格校验模式
# cjpm run --skip-build --name magic.scripts.package_release --run-args "--strict-lw"
```

> **提示**：进程技能的构建产物（`skills/{name}/target/release/bin/skill_{name}.exe`）  
> 与 `scripts/`、`COMPOSITION.yaml` 等技能资源会被打包到 `bin/skills/{name}/`，  
> 详细布局见下方「内置技能的发布形态」。

#### 打包脚本功能

- **自动版本检测**：从 `cjpm.toml` 文件自动读取版本号
- **自动平台检测**：自动检测当前操作系统和架构
- **精简打包**：自动排除 examples、tests 等非必要模块
- **宿主运行时依赖齐全**：顶层 `bin/` 包含所有运行时 DLL（plugin_spi / fountain / json4cj / cordis\_* …）
- **轻量插件支持**（v0.0.31+ 默认启用）：按规则 1.5 自动排除技能二进制目录下的宿主依赖 DLL（瘦身 −26.6%）；插件独有依赖声明 `uniqueDeps` 后自动随包，或由 `[LW-AUTO]` 兜底；打包末尾输出 `[LW-VERIFY]` 汇总，CI 可加 `--strict-lw` 即止即败
- **内置技能打包**：把含 `plugin.yaml` 的技能连同其可执行文件与自带资源打进 `bin/skills/{name}/`
- **版本标识别**：生成 `release/VERSION`（版本号 / 平台 / 构建时间）

#### 输出文件

打包完成后，将在 `release/` 目录生成发布包：

```
release/
├── agentskills-runtime-win-x64.tar.gz    # Windows x64 发布包
├── agentskills-runtime-linux-x64.tar.gz  # Linux x64 发布包
├── agentskills-runtime-darwin-arm64.tar.gz # macOS ARM64 发布包
└── .env.example                           # 环境变量配置模板
```

#### 发布包目录结构

```
release/
├── bin/                    # 可执行文件和所有宿主运行时 DLL
│   ├── agentskills-runtime.exe  # 主入口程序
│   ├── *.dll               # 宿主运行时依赖（plugin_spi / fountain / json4cj / cordis_* …）
│   └── skills/             # 技能与插件融合目录（技能 = SKILL.md + plugin.yaml + 可执行文件，同住此目录；无独立 plugins/ 顶层目录）
│       └── long-running-task/
│           ├── plugin.yaml
│           ├── SKILL.md
│           ├── scripts/
│           └── target/release/bin/
│               └── skill_long-running-task.exe   # ← 仅 exe，宿主依赖 DLL 已被规则 1.5 排除
├── magic/                  # 运行时模块
├── commonmark4cj/          # Markdown 解析器
├── yaml4cj/                # YAML 解析器
├── VERSION                 # 版本信息（含版本号、平台、构建时间）
└── .env.example            # 配置模板
```

#### 插件轻量化（v0.0.31+，默认启用）

**实测收益**：tar.gz 发布包从 675,818 KB（2026/11/3）下降到 **495,923 KB（2026/11/4）**，瘦身 **179,895 KB（−26.6% / −175.7 MB）**；技能二进制目录下宿主依赖 DLL 数量从 674/342.1 MB 降到 **DLL = 0**。

**默认瘦身机制（零额外参数）**：打包脚本 `package_release` 的 `isExcludedBy` 规则 1.5 会把 `skills/{name}/target/release/bin/` 下所有 `.dll / .so / .dylib` 自动排除——这些依赖 DLL 在宿主 bin/ 里本就齐全，L3 进程轨由 `CordisHostManager` 在 spawn 时把宿主 bin/ 前置注入 PATH（REQ-LW-001），L2 动态库轨由 `PluginDylibLoader` 在宿主启动时一次调用 `SetDllDirectory` 注册（REQ-LW-002）。插件发布包因此只含 exe / 业务逻辑 DLL + SKILL.md / plugin.yaml / scripts/ 等资产，不再携带数百个宿主依赖副本。

**独有依赖（宿主没有的 DLL）处理**（REQ-LW-005 / REQ-LW-007）：插件如果依赖宿主 bin/ 不提供的仓颉包，打包时按三条路径处理：

| 来源                                              | 行为                                                 | 日志标记                           |
| ----------------------------------------------- | -------------------------------------------------- | ------------------------------ |
| `plugin.yaml` 声明 `uniqueDeps: ["my_sdk"]` 且宿主已有 | 不随包                                                | `[LW-OK]`                      |
| `plugin.yaml` 声明但宿主没有                           | 从 `libs/{dep}` 或 `{dep}@org` 的构建产物取 DLL，写到该技能的两处副本 | `[LW-COPY]`                    |
| 未声明但插件构建产物里宿主没有的 DLL（自动兜底）                      | 同样随包，避免发布缺库包                                       | `[LW-AUTO]` + `[LW-HINT]` 提示补登 |

> **唯一性保护**：宿主 bin/ 自身 DLL 会被 `collectHostProvidedDlls` 计入（它同时扫描 `target/release/bin` 与 `target/release/<dep>/`，避免 PS-SKILLS 早于 PS-T029 执行时把 cordis 系依赖误判为独有）。

**严格校验开关**：

```bash
# 默认：校验失败只告警，打包仍完成
cjpm run --skip-build --name magic.scripts.package_release

# 严格模式：发现未登记 DLL 即中止打包（适合 CI）
cjpm run --skip-build --name magic.scripts.package_release --run-args "--strict-lw"
```

打包末尾会输出 `[LW-VERIFY] 汇总: 插件二进制 N 个, 随包独有DLL M 个, 二进制总体积 X MB` 与 `结果: PASSED / FAILED`。

**向后兼容**：没有 `uniqueDeps` 字段的旧 `plugin.yaml` 全部走自动兜底路径，打包不报错；`plugingen` 模板已在 header 区（保护区外）输出 `uniqueDeps: []` 占位，重新生成不会覆盖开发者填的值。完整工程文档见 `specs/plugin-lightweight/`。

#### 内置技能与插件的发布形态（技能-插件融合）

本项目采用**技能-插件融合机制**（`specs/plugin-system` 的 REQ-PS-007 技能+插件融合 / REQ-PS-016 去中心化自动发现）：一个插件 = `SKILL.md`（AI 行为）+ `plugin.yaml`（确定性能力清单与配置）+ 可执行文件，**三者同住在 `skills/{name}/` 目录**；运行时经 `PluginDiscoveryService` **扫描 `skills/` 自动发现 `plugin.yaml`**，**不存在独立的 `plugins/` 顶层目录**。

因此发布包内**只有 `bin/skills/{name}/`**，按形态分两类打包：

| 技能/插件形态         | 判定依据                              | 发布包落点                | 内容                                                                                                                                                   |
| --------------- | --------------------------------- | -------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| **进程隔离轨插件**（L3） | 含 `plugin.yaml` 且 `mode: process` | `bin/skills/{name}/` | `plugin.yaml` + `SKILL.md`；编译产物 `target/release/bin/skill_{name}.exe`；**技能自带资源**（`scripts/` 降级脚本、`COMPOSITION.yaml`、`DATA_CONTRACT.yaml`、`OPS.md` 等） |
| 纯 SKILL.md 技能   | 只有 `SKILL.md`（无 `plugin.yaml`）    | `bin/skills/{name}/` | `SKILL.md` + 技能资产                                                                                                                                    |

> ⚠️ **历史遗留：`bin/plugins/` 是错误产物，必须移除**。早期打包脚本（`src/scripts/package_release/main.cj` 的 PS-T016 段落）曾把 `skills/{name}/` 里的 `plugin.yaml`+`SKILL.md` 又抄一份到 `bin/plugins/{name}/` 并写一份 `plugin_manifest.json`。它与 `bin/skills/{name}/` 内容重叠、**运行时从不读取**，违反融合机制。该段落已废弃，新版本发布包不应再出现 `bin/plugins/` 目录（对应清理任务与布局约束见 `specs/PcClientInstallProvisioning` 与 `specs/RuntimeNativeInstaller`）。

关键点：**进程插件的 Python 脚本和编排文件与 exe 同根**（都在 `bin/skills/{name}/`）。  
例如 `long-running-task` 的 D 层降级后端（`cli_execute` / `llm` / `template`）依赖  
`scripts/` 下的 Python 脚本，`LrtScriptRunner` 按 `<技能根>/scripts` 解析，  
脚本再用相对路径读写 `output/xxx` —— 少了这一层，插件进程能起来但跑不出结果。

插件可执行文件的定位规则：`plugin.yaml` 的 `command` 是**相对宿主工作目录**的路径  
（宿主按 `${cwd}/${command}` 解析，见 `CordisHostManager.resolvePluginCommand`），  
所以应写成 `./skills/{name}/target/release/bin/skill_{name}.exe`。  
写成相对插件目录的短路径（`./target/release/bin/...`）时，宿主会兜底再探一次  
`skills/{name}/` 前缀并打 `plugin_command_relative_fallback` 警告；  
发布脚本静态校验（用例 `17.7-plugin-command-01`）会对短路径直接失败。

#### 使用发布包

```bash
# 1. 解压发布包
tar -xzf agentskills-runtime-win-x64.tar.gz

# 2. 配置环境变量
cp .env.example bin/.env
# 编辑 .env 文件配置 API 密钥

# 3. 运行服务
cd bin
./agentskills-runtime.exe 8080
```

> **注意**：必须在 `bin/` 目录下启动（而不是解压后的 `release/` 根目录）。  
> 插件根目录 `pluginsRoot` 默认为 `./plugins`（相对当前工作目录），  
> 在 `release/` 下执行会找不到 `release/plugins/`，导致所有插件不被加载。  
> 进程插件的 `command` 同样按 `${cwd}/${command}` 解析，只有在 `bin/` 下  
> 才能正确命中 `bin/skills/{name}/target/release/bin/skill_{name}.exe`。

### 版本发布流程

1. 更新 `cjpm.toml` 中的版本号
2. 更新 `CHANGELOG.md` 记录变更
3. 运行 `cjpm build` 构建项目（自动执行打包）
4. 上传发布包到 GitHub Releases 或 AtomGit Releases

> **注意**: 从 v0.0.21 版本开始，`cjpm build` 完成后会自动执行打包脚本，生成的发布包位于 `target/release` 目录。
>
> 手动打包命令仍然可用（可选，已编译过则加 `--skip-build` 跳过重复编译）：
>
> ```bash
> cjpm run --skip-build --name magic.scripts.package_release
> # CI 严格校验（发现未登记 DLL 即中止）：
> # cjpm run --skip-build --name magic.scripts.package_release --run-args "--strict-lw"
> ```

### API 端点

启动 API 服务后，以下端点将可用（所有 API 使用 `/api/v1/uctoo` 前缀）：

#### 技能管理 API

- **GET /api/v1/uctoo/agent_skills** - 获取可用技能列表
- **GET /api/v1/uctoo/agent_skills/:id** - 获取特定技能的详细信息
- **POST /api/v1/uctoo/skills/install** - 安装新技能
- **POST /api/v1/uctoo/agent_skills/edit** - 编辑现有技能
- **POST /api/v1/uctoo/agent_skills/del** - 删除技能
- **POST /api/v1/uctoo/skills/execute** - 执行技能
- **POST /api/v1/uctoo/skills/search** - 搜索技能

#### 其他 API

- **GET /api/v1/uctoo/health** - 健康检查端点
- **GET /api/v1/uctoo/mcp/stream** - MCP 服务器流式接口
- **WS /api/v1/uctoo/ws/chat** - WebSocket 聊天接口（支持 AI 对话和技能执行）

### WebSocket 聊天接口

WebSocket 端点 `/ws/chat` 提供实时 AI 对话和技能执行功能：

#### 连接地址

```
ws://127.0.0.1:8080/api/v1/uctoo/ws/chat
```

#### 消息格式

**发送聊天消息：**

```json
{
  "type": "chat",
  "content": "你好，请帮我分析这段代码"
}
```

**执行技能：**

```json
{
  "type": "execute_skill",
  "skill_id": "skill-name",
  "parameters": {
    "param1": "value1"
  },
  "timeout": "60s"
}
```

**获取技能列表：**

```json
{
  "type": "list_skills"
}
```

**心跳检测：**

```json
{
  "type": "ping"
}
```

#### 响应消息类型

- `welcome` - 连接建立时的欢迎消息
- `chat_response` - AI 对话响应
- `skill_result` - 技能执行结果
- `skills_list` - 技能列表
- `status` - 状态更新
- `error` - 错误消息
- `pong` - 心跳响应

#### 配置要求

WebSocket 聊天功能需要配置大模型 API Key。在 `.env` 文件中配置：

```env
# 华为云 MaaS 配置
MAAS_API_KEY=your_api_key_here
MAAS_BASE_URL=https://api.modelarts-maas.com/v2
```

支持的模型提供商包括：`maas`、`openai`、`deepseek`、`dashscope` 等。

## 使用方法

### 使用 DSL 创建技能

```cangjie
import { Skill, Tool } from "agentskills-runtime";

@Skill(
  name = "hello-world",
  description = "一个简单的问候用户技能",
  license = "MIT",
  metadata = {
    author = "您的姓名",
    version = "1.0.0",
    tags = ["问候", "示例"]
  }
)
public class HelloWorldSkill {
    @Tool(
      name = "greet",
      description = "按姓名问候用户",
      parameters = [
        { name: "name", type: "string", required: true, description: "要问候的人的姓名" }
      ]
    )
    public String greet(String name) {
        return "你好，" + name + "!";
    }
}
```

### 从 SKILL.md 加载技能

创建一个 `SKILL.md` 文件：

````markdown
---
name: example-skill
description: 演示 SKILL.md 格式的示例技能
license: MIT
metadata:
  author: 您的姓名
  version: "1.0"
---

# 示例技能

这是一个演示 SKILL.md 格式的示例技能。

## 提供的工具

### greet

按姓名问候用户。

**参数：**
- `name`（必需，字符串）：要问候的人的姓名

**示例：**
```bash
skill run example-skill:greet name=Alice
````

````

### 渐进式技能加载

```cangjie
let skillDir = "path/to/skill/directory"
let loader = ProgressiveSkillLoader(skillBaseDirectory: skillDir)
let skillManager = CompositeSkillToolManager()
let skills = loader.loadSkillsToManager(skillManager)
````

## 应用案例

### 🎯 自然语言查询数据库 - uctoo-api-skill 示例

**uctoo-api-skill** 是一个完整的后端 API 集成技能示例，展示了如何通过自然语言查询数据库。

#### 功能特点

- **自然语言转 API 调用**：用户可以用自然语言描述查询需求，技能自动转换为 API 调用
- **多数据库支持**：配合 uctoo backend 项目，支持连接多种类型数据库（MySQL、PostgreSQL、MongoDB 等）
- **任意数据库结构**：无需预先定义表结构，支持任意数据库结构的查询
- **通用查询能力**：支持用户管理、产品管理、订单管理、登录认证等功能

#### 使用示例

用户输入：*"请查询最近一周注册的用户列表"*

技能自动执行：

1. 分析用户意图（查询用户）
2. 确定时间范围（最近一周）
3. 构造 API 请求：`GET /api/uctoo/entity/10/0?filter={"created_at":{"gte":"2024-01-01"}}&sort=-created_at`
4. 返回格式化结果

> **API 规范说明**：uctoo 遵循 RESTFul 风格 API，查询接口格式为 `/api/{database}/{table}/{limit}/{page}`，支持 Prisma ORM 的 where 条件查询（filter 参数）和 orderBy 排序（sort 参数，负号表示降序）。详见 [uctoo API 设计规范](https://gitee.com/uctoo/uctoo/blob/master/apps/uctoo-backend/docs/uctooAPI%E8%AE%BE%E8%AE%A1%E8%A7%84%E8%8C%83.md)。

#### 技术实现

- 使用内置的 `http_request` 工具发起 HTTP 请求
- 自动 Token 管理机制，无需手动处理认证
- 支持完整的 CRUD 操作

查看完整示例：[src/examples/uctoo\_api\_skill](src/examples/uctoo_api_skill)

### 🚀 无需仓颉编程语言 - JavaScript SDK 快速集成

如果您不需要对 runtime 进行二次开发，**无需掌握和安装仓颉编程语言**，只需使用多语言 SDK 即可快速集成。

#### 集成步骤

**1. 安装 JavaScript SDK**

```bash
npm install @opencangjie/skills
```

**2. 安装运行时二进制发布版**

```bash
# 自动下载并安装 AgentSkills 运行时
npx skills install-runtime

# 或指定版本
npx skills install-runtime --runtime-version 0.0.16
```

**3. 配置 AI 模型**  
编辑运行时目录中的 `.env` 文件：

- **Windows**: `%USERPROFILE%\.agentskills-runtime\release\.env`
- **macOS/Linux**: `~/.agentskills-runtime/release/.env`

```ini
# 配置 AI 模型（以 DeepSeek 为例）
MODEL_PROVIDER=deepseek
MODEL_NAME=deepseek-chat
DEEPSEEK_API_KEY=your_deepseek_api_key_here
```

**4. 启动运行时**

```bash
npx skills start
```

**5. 安装并执行技能**

```bash
# 查找技能
npx skills find database

# 安装技能
npx skills add ./my-database-skill

# 执行技能
npx skills run my-database-skill -p '{"query": "查询用户信息"}'
```

#### 编程 API 使用

```typescript
import { createClient } from '@opencangjie/skills';

const client = createClient({
  baseUrl: 'http://127.0.0.1:8080'
});

// 列出技能
const skills = await client.listSkills();

// 执行技能
const result = await client.executeSkill('database-skill', {
  query: '查询最近一周注册的用户'
});

console.log(result.output);
```

#### 优势

- **渐进式 AI 能力**：在原有项目中渐进式实现 "+AI" 能力
- **零学习成本**：无需学习仓颉编程语言
- **快速集成**：几行代码即可集成 AI 技能
- **跨平台支持**：支持 Windows、macOS、Linux

查看完整 SDK 文档：[sdk/javascript/README\_cn.md](sdk/javascript/README_cn.md)

### 多语言 SDK 使用示例

#### JavaScript/TypeScript 示例

```javascript
import { AgentSkillsRuntime } from '@agentskills/runtime';

// 初始化运行时
const runtime = new AgentSkillsRuntime({
  baseUrl: 'http://localhost:8080',
  apiKey: 'your-api-key'
});

// 加载并执行技能
const result = await runtime.executeSkill('example-skill', {
  name: 'Alice',
  age: 30
});

console.log('执行结果:', result);
```

#### Python 示例

```python
from agentskills import Runtime

# 初始化运行时
runtime = Runtime(
    base_url="http://localhost:8080",
    api_key="your-api-key"
)

# 加载并执行技能
result = runtime.execute_skill("example-skill", {
    "name": "Alice",
    "age": 30
})

print(f"执行结果: {result}")
```

#### Java 示例

```java
import com.agentskills.Runtime;
import com.agentskills.SkillResult;

// 初始化运行时
Runtime runtime = Runtime.builder()
    .baseUrl("http://localhost:8080")
    .apiKey("your-api-key")
    .build();

// 加载并执行技能
Map<String, Object> parameters = new HashMap<>();
parameters.put("name", "Alice");
parameters.put("age", 30);

SkillResult result = runtime.executeSkill("example-skill", parameters);
System.out.println("执行结果: " + result.getOutput());
```

## 开发指南

### 开发环境搭建

```bash
# 安装依赖
cjpm install

# 运行测试
cjpm test

# 代码检查
cjpm check
```

## 项目结构

```
apps/agentskills-runtime/
├── cjpm.toml                            # 仓颉包配置
├── build.cj                             # 构建脚本
├── README.md                            # 项目文档
├── README_cn.md                         # 中文项目文档
├── LICENSE                              # 许可证信息
├── docs/                                # 文档
│   ├── architecture.md                  # 架构概述
│   ├── quickstart.md                    # 快速入门指南
│   ├── builtin-tools.md                 # 内置工具文档
│   └── api-reference.md                 # API 参考
├── src/                                 # 源代码
│   ├── app/                            # 应用服务器模块
│   │   ├── main.cj                     # 应用主入口
│   │   ├── core/                       # 核心组件
│   │   │   ├── server/                 # HTTP/HTTPS服务器
│   │   │   ├── router/                 # 路由系统
│   │   │   ├── middleware/             # 中间件
│   │   │   ├── http/                   # HTTP请求/响应
│   │   │   └── database/               # 数据库连接池
│   │   ├── routes/                     # 路由处理
│   │   │   ├── skill/                  # 技能路由
│   │   │   └── tool/                   # 工具路由
│   │   ├── controllers/                # 控制器
│   │   ├── services/                   # 业务服务
│   │   ├── middlewares/                # 中间件实现
│   │   └── registry/                   # 自动路由注册
│   ├── skill/                          # 技能相关功能
│   │   ├── domain/                     # 技能领域模型
│   │   ├── infrastructure/             # 技能基础设施组件
│   │   └── application/                # 技能应用服务
│   ├── tool/                           # 工具模块
│   │   ├── tool_dispatcher.cj          # 工具调度器
│   │   ├── permission_checker.cj       # 权限检查器
│   │   ├── builtin_tools_registry.cj   # 内置工具注册
│   │   └── file_tools.cj               # 文件工具实现
│   ├── security/                       # 安全模块
│   │   ├── wasm_sandbox/               # WASM 沙箱
│   │   └── access_control/             # 访问控制
│   ├── runtime/                        # 运行时核心
│   ├── utils/                          # 工具函数
│   └── examples/                       # 示例实现
├── specs/                               # 规范文档
├── skills/                              # 示例和参考技能
├── sdk/                                 # 多语言 SDK 实现
│   ├── javascript/                     # JavaScript/TypeScript SDK
│   ├── python/                         # Python SDK
│   ├── java/                           # Java SDK
│   ├── go/                             # Go SDK
│   ├── rust/                           # Rust SDK
│   └── csharp/                         # C# SDK
└── tests/                               # 测试实现
```

## 依赖关系

此实现利用了仓颉生态系统中的现有库：

- `yaml4cj`：用于解析 SKILL.md 文件中的 YAML 前置元数据
- `commonmark4cj`：用于根据 CommonMark 规范处理 SKILL.md 文件中的 markdown 内容
- `stdx`：用于各种实用函数

### 多语言 SDK 依赖

各语言 SDK 依赖相应的生态系统：

- **JavaScript**: npm 包管理器，依赖主流 AI 库如 langchain、openai-api
- **Python**: pip 包管理器，依赖 numpy、scikit-learn、transformers 等
- **Java**: Maven/Gradle，依赖 Spring Boot、Apache HttpComponents
- **Go**: Go modules，依赖 gin、gorilla/websocket 等
- **Rust**: Cargo，依赖 tokio、serde、reqwest 等
- **C#**: NuGet，依赖 .NET Core 相关包

### 基本使用

```cangjie
import magic.agentskills.runtime

// 创建技能运行时实例
let runtime = SkillRuntime()

// 加载技能
let skill = runtime.loadSkill("path/to/skill")

// 执行技能
let result = skill.execute(params)
```

### 技能开发示例

```cangjie
import magic.agentskills.runtime
import magic.agentskills.skill.domain.models.skill_manifest

// 定义技能清单
let manifest = SkillManifest {
    name: "example_skill",
    version: "1.0.0",
    description: "示例技能",
    author: "UCToo",
    parameters: [],
    implementation: "./skill_impl.cj"
}

// 创建技能运行时
let runtime = SkillRuntime()

// 加载并执行技能
let skill_result = runtime.execute(manifest, {})
```

## 文档资源

- [完整文档](docs/)
- [API 参考](docs/api-reference.md)
- [开发指南](docs/skill-development.md)

### 规范驱动开发文档

- [AgentSkills 标准规范](specs/003-agentskills-enhancement/spec.md)
- [数据模型定义](specs/003-agentskills-enhancement/data-model.md)
- [实现计划](specs/003-agentskills-enhancement/plan.md)

## 贡献指南

欢迎参与项目贡献！请查看 [CONTRIBUTING.md](CONTRIBUTING.md) 了解详情。

请参阅文档中的贡献指南。

### 贡献方式

1. **代码贡献**: 提交 Pull Request 改进代码
2. **文档完善**: 帮助完善技术文档和使用指南
3. **问题反馈**: 报告 Bug 或提出功能建议
4. **技能开发**: 开发新的技能示例
5. **SDK 开发**: 为新的编程语言开发 SDK
6. **语言适配器**: 开发新的语言适配器和绑定
7. **生态系统集成**: 集成主流开发工具和平台

### 开发流程

```bash
# Fork 项目
# 创建功能分支
git checkout -b feature/your-feature

# 提交更改
git commit -am 'Add new feature'

# 推送分支
git push origin feature/your-feature

# 创建 Pull Request
```

## 项目状态

- [x] 核心运行时实现
- [x] 安全沙箱机制
- [x] 标准兼容性验证
- [ ] 性能优化
- [ ] 生产环境部署
- [ ] 社区生态建设

## 整体流程与关键技术

### 核心工作流程

1. **技能发现与加载**
   - 自动扫描配置目录中的技能文件
   - 解析 SKILL.md 文件的 YAML 前置元数据
   - 验证技能格式和依赖关系
2. **安全执行环境**
   - WASM 沙箱提供隔离执行环境
   - 基于能力的权限控制系统
   - 资源使用监控和限制
3. **技能执行与编排**
   - 动态参数解析和验证
   - 技能间依赖关系管理
   - 执行结果收集和处理

### 关键技术组件

- **Skill Manifest Parser**: 解析和验证 SKILL.md 文件格式
- **WASM Runtime**: 安全的技能执行环境
- **Capability Manager**: 细粒度的权限控制系统
- **Resource Monitor**: 资源使用监控和配额管理
- **Dependency Resolver**: 技能依赖关系解析
- **Execution Orchestrator**: 技能执行编排引擎

## 许可证

本项目采用 MIT 许可证，详情请见 [LICENSE](LICENSE) 文件。

## 联系方式

- 项目主页: <https://atomgit.com/uctoo/agentskills-runtime>
- 问题反馈: <https://atomgit.com/uctoo/agentskills-runtime/issues>
- 邮件联系: <contact@uctoo.com>
- 微信交流群: 请通过项目主页获取入群二维码

## 致谢

感谢以下开源项目和社区的支持：

### 技术标准

- [AgentSkills 开放标准](https://github.com/agentskills/agentskills)
- [MCP (Model Context Protocol)](https://modelcontextprotocol.io/)

### 编程语言

- [仓颉编程语言](https://cangjie-lang.cn/)
- [WebAssembly](https://webassembly.org/)

### 开源工具

- [UCToo](https://gitee.com/uctoo/uctoo)
- [CangjieMagic](https://gitcode.com/Cangjie-TPC/CangjieMagic)
- [Fountain](https://gitcode.com/Cangjie-SIG/fountain)
- 各种优秀的开源库和工具

### 参考资料

- [只需免费AI就能用仓颉开发强大Agent](https://mp.weixin.qq.com/s/jcUVuj7bLs9DaHLhol4-Hg)
- [深度解析agent skill标准](https://mp.weixin.qq.com/s/qFae5uqJsOAEkn1LN12tuA)

### 捐赠人

<p>  
  <img src="public/logo/CCF2023logo.png" alt="CCF 2023 Logo" width="220" />  
  \&nbsp;\&nbsp;  
  <img src="public/logo/guanghualogo.png" alt="Guanghua Logo" width="220" />  
</p>

---

**AgentSkills-runtime - 让 AI 开发更简单、更安全、更快捷！**
