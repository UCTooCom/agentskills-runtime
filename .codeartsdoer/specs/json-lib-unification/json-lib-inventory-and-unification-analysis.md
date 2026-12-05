# agentskills-runtime JSON 库现状盘点与统一方案分析

> 版本：v1.0　生成日期：2026-09-13
> 触发背景：在修复 `lrt_composition_runner.cj` 12 个编译错误时，暴露出项目内**两套 JsonValue 类型混用**的问题（`stdx.encoding.json.JsonValue` 与 `jsonvalue.JsonValue`），进而需要盘点全项目 JSON 库的真实分布，并回答「统一成哪一套最好」。
> 统计口径：`src/` + `skills/` 为**一方代码**（我们维护）；`libs/` 为 **vendored 第三方库**（上游维护，尽量少动）。
> 统计方法：正则扫描 `import` 语句，扫描范围 `.cj` 文件共 3660 个。

---

## 〇、结论速览（TL;DR）

| 问题 | 结论 |
|---|---|
| 目前有几套 JSON 库？ | **4 套**：`stdx.encoding.json`（事实标准）、`json4cj`（宏 serde 层，**构建于 stdx 之上**）、`jsonvalue`（动态值，**独立实现**）、`kaca_json`（**纯仓颉，零 stdx 依赖**） |
| 统一成哪一套最好？ | **`kaca_json`** —— 唯一「纯仓颉、零 stdx 依赖、可完全自主修复」的选项，与 http_lib 替换 stdx.net.http 的既定战略同源 |
| 能一步到位吗？ | **不能**。`json4cj` 与 `stdx.encoding.json` 存在**同源关系**（json4cj 是 stdx DOM 上的宏层），且 ORM 代码生成器大量依赖它；需分阶段 |
| 最大约束是什么？ | 仓颉 SDK 与 fountain/ORM/各个 vendored 库**内部**的 JSON 用法**不可改**（上游代码）；统一只能覆盖**一方代码 + 未来新代码** |
| 建议路径 | 冻结（禁新增）→ 新代码一律 kaca_json → 逐处迁移一方代码 → `jsonvalue` 可优先退场（仅 30 文件） |

---

## 一、现状盘点：项目里到底有几套 JSON 库

### 1.1 四套库的画像

| # | 库 | 性质 | 依赖基础 | output-type | 一方代码使用 | vendored 使用 | 能否自主修复 |
|---|---|---|---|---|---|---|---|
| 1 | **`stdx.encoding.json`** | 扩展库 DOM（官方） | stdx（含 C FFI 底层） | 动态库 | **393** 文件 | 143 文件 | ❌ 属 SDK，只能等官方 |
| 2 | **`json4cj`** | 宏驱动 serde（Jackson 风格） | **构建于 `stdx.encoding.json` 之上** | dynamic | **83** 文件 | 34 文件 | ⚠️ 可改宏层，但底层仍受 stdx 制约 |
| 3 | **`jsonvalue`** | 动态值（对标 serde_json::Value） | 独立实现（ystyle） | static | **30** 文件 | 31 文件 | ⚠️ 可改，但生态最窄 |
| 4 | **`kaca_json`** | JSON/JSON5 解析与序列化 | **零 stdx 依赖**（仅 std + kaca_*） | static | **0** 文件 | 11 文件（全在 http_lib） | ✅ **完全自主可控** |

### 1.2 关键证据

**证据 A：`json4cj` 不是独立的 JSON 引擎，它是 stdx DOM 上的宏包装层。**

`libs/json4cj/cjpm.toml` 自述：
> "A Jackson-inspired JSON serialization library for Cangjie, powered by compile-time macro code generation with zero runtime overhead."

实测其内部 **31 个源文件** import 了 `stdx.encoding.json`，包括核心的 `json_serializable.cj`、`jsonmacro/class_stream_serializer.cj`、`jsonmacro/class_stream_deserializer.cj`。

→ **这意味着 `json4cj` 与 `stdx.encoding.json` 不是竞争关系，而是「宏生成代码 + stdx DOM 运行时」的叠加关系。** 统一 JSON 库时，这两者必须作为**一个整体**考虑，不能拆开谈。

**证据 B：`kaca_json` 明确宣称零 stdx 依赖。**

`libs/kaca_json/README.md` 第一句：
> "**本项目 不依赖 stdx** — 所有依赖仅来自仓颉 `std` 标准库和 `kaca_*` 系列项目。"

合规与质量：
- RFC 8259 / ECMA-404 语义对齐测试：**18/18 通过**
- JSON5 语义测试：**9/9 通过**
- 严格 JSON 与 Fast 路径一致性门禁：**4/4 通过**
- 全量回归：**43/43 通过**（统计日期 2026-04-29）
- `output-type = "static"`（静态库，无 DLL 导出冲突）
- API 完备：`JSON.parse/parseFast/parseJson5/stringify/path/pathFirst` + `JsonPatch`（RFC 6902）+ `JsonValue` 助手（`requireXxx`/`asXxxOrNull`/`push`/`put`）

**证据 C：`kaca_json` 当前已被引入依赖图，但仅被 http_lib 消费。**

引用者全部落在 `libs/http_lib/`（`cjpm.toml` + `src/message/json_helper.cj` + 各 example），**一方代码零使用**。这正是 http-lib-migration 引入的那条依赖链：

```
http_lib ──依赖──> kaca_json          （JSON，纯仓颉）
        ──依赖──> jinguissl(_core)    （TLS/加密，纯仓颉）
        ──依赖──> kaca_cookies        （Cookie）
        ──依赖──> compress4cj         （压缩）
        ──依赖──> quic_cj ──> channel_cj
```

→ **我们已经为 kaca_json 付出了「已在依赖图中」的成本，但还没拿到它的收益。** 这是统一方案中最「顺路」的一个切入点。

### 1.3 分布热力图（一方代码）

```
stdx.encoding.json ████████████████████████████████████████ 393  ← 绝对主导
json4cj            ████████                                  83  ← 全部是 ORM/PO 模型
jsonvalue          ███                                       30  ← L3 插件 + host 服务桥
kaca_json          (无)                                       0  ← 空白，待开拓
```

### 1.4 三方库按用途归类（为什么它们各自存在）

| 用途 | 事实使用的库 | 说明 |
|---|---|---|
| **ORM 实体序列化** | `json4cj`（83） | `src/app/models/uctoo/*PO.cj` 全部用 `@JsonSerializable` 宏；由 `crudgen`/`CrudGenerator` 代码生成器批量产出 |
| **API 请求/响应 DOM 操作** | `stdx.encoding.json`（393） | 控制器、服务层的主流体 |
| **L3 插件 ↔ 宿主 服务桥** | `jsonvalue`（30） | `ctx.invoke` 的 `Array<JsonValue>` 签名决定（`cordis_plugin/src/plugin_runtime.cj:115`）；`LrtPersistService`、`lrt_*` 系列、`cordis_host_services.cj` |
| **YAML 解析后的 DOM** | `stdx.encoding.json` | `yaml4cj.yaml.decode` 返回 stdx 的 `JsonObject` |
| **HTTP 内部 JSON 处理** | `kaca_json` | http_lib 内部；一方代码不可见 |

---

## 二、为什么会变成四套：三条历史动因

### 动因 1：stdx 是官方默认，先入为主（393 文件）
项目主体（控制器/服务/工具）从一开始就用 stdx 的 JSON DOM，形成最大存量。

### 动因 2：ORM 代码生成器选定了 json4cj 宏（83 文件）
`json4cj` 的 `@JsonSerializable` 宏能**编译期零运行时开销**地生成 PO 的序列化代码，这对 70+ 个 `*PO.cj` 是刚需。代价是它与 stdx DOM 是绑定关系。

### 动因 3：http_lib 迁移带入 kaca_json（11 文件，但 0 一方使用）
你提到的 10053 bug（stdx.net.http 底层连接写入失败，**无法自主修复**）触发了 http-lib-migration，http_lib 的 6 个 git 依赖被本地化为 path 依赖，**kaca_json 因此进入依赖图**。这是一次「为可修复性付出架构代价」的成功决策，只是 JSON 侧的收益尚未兑现。

### 补充动因 4：cordis-cj（L3 插件轨）带入 jsonvalue（30 文件）
`jsonvalue` 是 cordis-cj 生态的既成事实（`ctx.invoke` 签名固定为 `Array<jsonvalue.JsonValue>`），插件侧别无选择。

---

## 三、统一成哪一套最好：候选逐一评估

### 3.1 评估维度与权重

| 维度 | 权重 | 理由 |
|---|---|---|
| **可自主修复性** | ★★★★★ | 这是 http_lib 决策的根本理由；10053 的教训：不可修复的底层 = 不可控的生产事故 |
| **零 stdx 依赖** | ★★★★★ | stdx 走 C FFI/dynamic，是「不可修复性」的根源 |
| **功能完备度** | ★★★★ | 需覆盖 DOM 操作、宏序列化、JSON5 |
| **迁移成本** | ★★★★ | 存量 393 文件，成本直接决定可行性 |
| **生态/上游活跃度** | ★★★ | 影响长期维护 |

### 3.2 候选对比

| 候选 | 可自主修复 | 零 stdx | 功能完备 | 迁移成本 | 结论 |
|---|---|---|---|---|---|
| **`stdx.encoding.json`** | ❌ 属 SDK | ❌ 依赖 C FFI | ✅ | 0（已是主流） | **不可选** —— 正是要摆脱的对象 |
| **`json4cj`** | ⚠️ 宏层可改，底层不可改 | ❌ 构建于 stdx 之上 | ✅ 宏能力独特 | 中 | **不可作为统一目标** —— 它把 stdx 依赖焊死在编译产物里 |
| **`jsonvalue`** | ⚠️ 可改 | ✅ 独立 | ⚠️ 仅动态值，无宏 | 低（仅 30 文件） | 可作为**过渡**，但生态最窄、无 JSON5、无宏 |
| **`kaca_json`** | ✅ **完全自主** | ✅ **零 stdx 依赖** | ✅ RFC 8259 + JSON5 + Patch | 高（393 文件） | **✅ 推荐目标** |

### 3.3 为什么 `kaca_json` 是最优解

1. **战略一致性**：项目已经用 http_lib 替换 stdx.net.http，**其核心理由（纯仓颉 → 可自主修复）完全适用于 kaca_json**。JSON 库统一与 HTTP 库替换是同一战略的两个战场，选 kaca_json 让两者收敛到同一原则：**「底层依赖必须可自主修复」**。

2. **已经在依赖图里**：kaca_json 经 http_lib 已本地化到 `libs/kaca_json`，是 path 依赖，**边际引入成本约等于零**。相比之下引入任何新库都要付出新的 vendor + 依赖链成本。

3. **功能不输 stdx**：RFC 8259/ECMA-404（18/18）+ JSON5（9/9）+ 一致性门禁（4/4）+ 全量（43/43），且额外提供 stdx **没有**的 `JSON5`、`parseFast`（性能路径）、`JsonPath`、`JsonPatch`（RFC 6902）。

4. **`static` 输出**：与 http_lib 一致的静态库形态，规避 DLL 导出冲突（项目已有 `--allow-multiple-definition` 的 link-option，说明历史上踩过符号冲突）。

5. **`org` 与 `project` 双保险**：kaca_json 与 http_lib 出自同一作者生态（changeden），维护协同性更好。

### 3.4 必须正视的两个硬约束（诚实记录）

**约束一：`json4cj` 的宏能力在 kaca_json 中暂无对等物。**

`@JsonSerializable` 宏为 70+ 个 PO 类生成零开销序列化代码。kaca_json 是**动态值库**（`JSON.parse` → `JsonValue`），**不提供**类↔JSON 的宏/反射映射。
→ 若强行迁移 PO 层，需要：① 手写 `toJson/fromJson`（70+ 类，成本高、易错）；② 或在 kaca_json 之上自建宏层（工作量大，等于重写 json4cj）。
→ **结论：ORM/PO 层（83 文件）应划入「暂不迁移」范围**，或作为长期独立课题。这是本方案最大的现实妥协。

**约束二：仓颉 SDK 与 vendored 库内部的 JSON 用法不可改。**

- `libs/fountain/*`、`libs/activemq4cj`、`libs/cordis-cj`、`libs/http_lib` 等 **vendored** 代码使用 stdx/json4cj/kaca_json，属上游实现细节，改动会破坏可维护性与上游合并能力。
- `jsonvalue` 在插件侧的 `ctx.invoke` 签名中**被框架焊死**（`Array<jsonvalue.JsonValue>`），插件侧无法单方面替换。
→ **结论：统一只能在「一方代码的自主可写部分」推进**，目标应定为「**停止扩散 + 逐步收敛**」，而非「一次性全仓替换」。

---

## 四、推荐方案：分阶段收敛（而非大爆炸替换）

### 总原则

> **冻结 → 收敛 → 隔离**：不再新增 json4cj/stdx/jsonvalue 的使用点；新代码一律 kaca_json；无法迁移的部分显式隔离并记录。

### Phase 0：冻结与护栏（立即可做，零风险）

1. 在 CI/自检脚本中加入「新增 JSON 库使用点」检测：一方代码中 `import json4cj` / `import stdx.encoding.json` 的**文件数不得增长**（冻结基线：83 / 393）。
2. 更新编码规范：新写的 `.cj` 文件一律 `import kaca_json`；确需宏 serde 的 PO 新类报备。
3. 在 `docs/` 下补一份《JSON 库使用规约》，写明四套库的适用边界（见本文 1.4 表）。

### Phase 1：新代码全面采用 kaca_json（低风险，收益即时）

- 新增的 controller / service / skill / 工具，统一 `import kaca_json`。
- 提供一层薄适配（可选）：`jsonx.cj` 封装 `parse/stringify`，屏蔽库差异，便于未来再切换。

### Phase 2：迁移 `jsonvalue` → `kaca_json`（成本最低，优先做）

- **范围**：30 个一方文件（L3 插件 + host 服务桥）。
- **障碍**：`ctx.invoke(service, method, args: Array<jsonvalue.JsonValue>)` —— cordis-cj 的签名约束。
- **可行路径**：
  - 方案 A：在插件侧保留 `jsonvalue` 仅用于 **ctx.invoke 边界**（出入参转换），内部逻辑全部改用 kaca_json。边界处做 `Array<jsonvalue.JsonValue>` ↔ `kaca_json.JsonValue` 转换。
  - 方案 B：若 cordis-cj 可改（它是 vendored 且我们有 vendor 权限），把 `invoke` 签名泛化/适配到 kaca_json。**代价大，且要跟随上游，暂不推荐。**
- **建议**：采方案 A —— **把 jsonvalue 收缩为「进程间协议边界类型」**，不再承担业务逻辑中的 JSON 操作。这样 30 文件可降到约 5-8 个纯边界文件。

### Phase 3：迁移主流量 `stdx.encoding.json` → `kaca_json`（高成本，分批）

- **范围**：393 个一方文件，按模块分批（建议顺序：工具类 → 服务层 → 控制器 → Agent 核心）。
- **注意**：`yaml4cj.yaml.decode` 返回 **stdx 的 `JsonObject`** ——YAML 与 JSON 的边界处需转换适配（本方案的典型技术债点）。
- **验收**：每批迁移后跑全量单测 + 编译，禁止一次性大改。

### Phase 4（长期课题）：ORM 层 eval

- 评估在 kaca_json 之上重建宏 serde 的可行性（对标 json4cj 的 `@JsonSerializable`）。
- 或评估 `crudgen` 代码生成器改为直接产出 kaca_json 版 PO 存取代码。
- **在 Phase 4 有结论前，`json4cj` 保持在依赖图中。**

### 预期终局

| 库 | 终局定位 |
|---|---|
| `kaca_json` | ✅ **一方代码统一 JSON 库**（业务逻辑、DOM、JSON5、Patch） |
| `json4cj` | ⚠️ 仅 ORM/PO 宏序列化（Phase 4 前保留）；不再扩散 |
| `jsonvalue` | ⚠️ 仅 cordis L3 `ctx.invoke` **协议边界类型**；不再扩散 |
| `stdx.encoding.json` | ⚠️ 仅存在于 vendored 库内部 + yaml4cj 边界；一方代码清零 |

---

## 五、风险与缓解

| 风险 | 等级 | 缓解 |
|---|---|---|
| 393 文件迁移引入行为差异 | **高** | 分批 + 每批全量单测；优先选有测试覆盖的模块；保留回滚点 |
| YAML↔JSON 边界类型不匹配（yaml4cj 产出 stdx JsonObject） | 中 | 写一层转换适配；已在 `lrt_composition_runner.cj` 遇到同类问题（见附录） |
| kaca_json 与 json4cj 宏能力不对等 | **高** | 明确 Phase 4 为独立课题；本轮不承诺 ORM 层迁移 |
| cordis-cj 的 `ctx.invoke` 签名焊死 jsonvalue | 中 | Phase 2 采「边界隔离」方案，不改 vendored 签名 |
| 上游 vendored 库升级带入新 JSON 用法 | 低 | Phase 0 的冻结护栏 + 升级时复核 |
| kaca_json 自身成熟度 | 中 | 先做**试点迁移**（选 1-2 个模块），验证后再全面推进 |

---

## 六、立即可执行的下一步（建议）

1. **本周**：落 Phase 0 冻结护栏 + 《JSON 库使用规约》文档。
2. **下周**：做 Phase 2 试点——把 `skills/long-running-task/src/*.cj` 的**内部** JSON 逻辑迁到 kaca_json，仅在 `ctx.invoke` 边界保留 jsonvalue。这是本方案最好的试点，因为：
   - 该技能有 39 个单测保护（`lrt_harness.py --suite unit`）；
   - 刚修过两套 JsonValue 混用的 bug，**迁移动机最直接**；
   - 文件少（21 个），失败成本低。
3. **之后**：据试点结论决定是否推进 Phase 3。

---

## 附录 A：本次暴露的具体 bug（作为本报告的现实依据）

修复 `lrt_composition_runner.cj` 的 12 个编译错误时，根因之一即**两套 JsonValue 混用**：

- 该文件第 38 行 `import stdx.encoding.json.{JsonValue, ...}`（**YAML 解析**用）；
- 但 §14.2 新增代码沿用 `LrtPersistService` 的 **jsonvalue** API（`JsonValue.String/Null/from`、`case JsonValue.Map(f)`）；
- 结果：`'String' is not a member of class 'JsonValue'`、`enum pattern is not matched`、`undeclared identifier 'f'`（连锁误报）。

**临时修法**（保留，作为过渡期的标准写法）：
```cangjie
import stdx.encoding.json.{JsonValue as StdJsonValue, JsonObject, JsonKind}
import jsonvalue.*
```
即：**两套并存时必须给 stdx 的 JsonValue 起别名**，并对使用边界做注释说明。

→ 这正是「四套库共存」在**单文件级别**爆炸的实证。本报告的目标即消除这类认知负担。

## 附录 B：统计口径与原始数据

- 扫描范围：`src/`、`skills/`（一方）+ `libs/`（vendored），`.cj` 文件共 **3660** 个。
- 统计方法：正则匹配 `import <lib>` 语句；同一文件多次 import 计 1。
- 一方代码：`stdx.encoding.json` 393 / `json4cj` 83 / `jsonvalue` 30 / `kaca_json` 0。
- vendored：`stdx.encoding.json` 143 / `json4cj` 34 / `jsonvalue` 31 / `kaca_json` 11。
- 关键验证：`libs/json4cj/src` 内 **31 个文件**引用 `stdx.encoding.json`（证明 json4cj 构建于 stdx 之上）。
