# JSON 库统一（json-lib-unification）— 需求规格

> 版本：v1.0　创建日期：2026-09-13
> 关联：[`json-lib-inventory-and-unification-analysis.md`](./json-lib-inventory-and-unification-analysis.md)（现状盘点与选型论证）、[`tasks.md`](./tasks.md)（任务分解与进度）、[`../http-lib-migration/`](../http-lib-migration/)（同源战略：纯仓颉库替换 stdx）

---

## 1. 背景与动机

### 1.1 直接触发
在修复 `skills/long-running-task/src/lrt_composition_runner.cj` 的 12 个编译错误时，暴露出**同一文件内两套 `JsonValue` 类型混用**：
- `stdx.encoding.json.JsonValue`（YAML 解析路径）
- `jsonvalue.JsonValue`（host 服务 `ctx.invoke` 返回值路径）

二者互不兼容，导致 `'String' is not a member of class 'JsonValue'`、`enum pattern is not matched` 等一连串（含连锁误报）错误。**这是「多套 JSON 库共存」在单文件级别的爆炸实证。**

### 1.2 根本动因
项目历史上因不同需求引入了四套 JSON 库：

| 动因 | 带入的库 | 说明 |
|---|---|---|
| 官方默认，先入为主 | `stdx.encoding.json` | 项目主体 393 文件使用 |
| ORM 代码生成需宏 serde | `json4cj` | 70+ 个 `*PO.cj` 依赖 `@JsonSerializable`；**构建于 stdx 之上** |
| **http_lib 替换 stdx.net.http** | `kaca_json` | 因 stdx.net.http 底层 **10053 bug 无法自主修复**，改用纯仓颉 http_lib，其依赖链带入 kaca_json |
| cordis-cj（L3 插件轨） | `jsonvalue` | `ctx.invoke` 签名固定为 `Array<jsonvalue.JsonValue>` |

### 1.3 时代背景（关键判据）
http_lib 替换 stdx.net.http 的**根本理由**是：stdx 走 C FFI/动态库，出现底层 bug（如 10053 连接写入失败）时**无法自主修复**；而纯仓颉实现（http_lib）**完全自主可控**。

**该判据完全适用于 JSON 库。** 因此 JSON 库统一与 HTTP 库替换是**同一战略的两个战场**，应按同一原则选型：**底层依赖必须可自主修复**。

---

## 2. 目标与非目标

### 2.1 目标
- **G1**：盘点项目内 JSON 库的真实分布与依赖关系，形成可核验的基线数据。
- **G2**：确定统一目标库，并给出论证（为什么是它、为什么不是其它）。
- **G3**：制定**可分批执行、可回滚**的收敛路径，而非一次性大爆炸替换。
- **G4**：建立护栏，**阻止 JSON 库使用面继续扩散**。
- **G5**：消除同类 bug 的根源——同一文件/同一逻辑内出现两套 JsonValue。

### 2.2 非目标（明确排除）
- **NG1**：不追求「一次性把全部 393 个文件的 stdx JSON 换掉」。上游 vendored 库与 SDK 内部用法不可改。
- **NG2**：不在本轮解决 ORM/PO 层（83 文件）的宏 serde 迁移——kaca_json 无对等宏能力，属下独立长期课题。
- **NG3**：不改动 `cordis-cj` 的 `ctx.invoke` 签名（vendored + 跟随上游）。
- **NG4**：不改动任何 vendored 第三方库内部实现。

---

## 3. 统一目标库：选型结论

### 3.1 结论
> **统一目标库 = `kaca_json`**

### 3.2 选型矩阵

| 候选 | 可自主修复 | 零 stdx 依赖 | 功能完备 | 迁移成本 | 可行 |
|---|---|---|---|---|---|
| `stdx.encoding.json` | ❌ 属 SDK | ❌ C FFI | ✅ | 0 | ❌ 正是要摆脱的对象 |
| `json4cj` | ⚠️ 宏层可改，底层不可 | ❌ **构建于 stdx 之上** | ✅ | 中 | ❌ 把 stdx 依赖焊死进产物 |
| `jsonvalue` | ⚠️ 可改 | ✅ 独立 | ⚠️ 仅动态值 | 低 | ⚠️ 可作过渡，但生态窄、无 JSON5/宏 |
| **`kaca_json`** | ✅ **完全自主** | ✅ **零 stdx 依赖** | ✅ **RFC8259+JSON5+Patch** | 高 | ✅ **推荐** |

### 3.3 选型理由（五条）
1. **战略一致性**：与 http_lib 替换 stdx.net.http 同源——**纯仓颉 ⇒ 可自主修复**。
2. **已在依赖图中**：经 http_lib 已本地化为 `libs/kaca_json` path 依赖，**边际引入成本≈0**。
3. **功能不输且更强**：RFC 8259/ECMA-404 **18/18**、JSON5 **9/9**、一致性门禁 **4/4**、全量 **43/43**；额外提供 stdx 没有的 `JSON5`、`parseFast`、`JsonPath`、`JsonPatch`(RFC 6902)。
4. **`output-type = static`**：与 http_lib 一致，规避 DLL 导出冲突。
5. **同生态**：与 http_lib 同作者生态，维护协同性更好。

---

## 4. 功能需求

| ID | 需求 | 验收标准 |
|---|---|---|
| **REQ-JU-001** | 建立 JSON 库使用基线 | 产出可复现的统计数据：一方 `stdx`=393 / `json4cj`=83 / `jsonvalue`=30 / `kaca_json`=0；vendored 143/34/31/11 |
| **REQ-JU-002** | 确定并记录统一目标库 | 选型结论 + 论证写入 spec，且列出各候选的否决理由 |
| **REQ-JU-003** | 冻结使用面扩散 | 自检脚本能检出「一方代码新增 `import json4cj`/`import stdx.encoding.json`」并使检查失败 |
| **REQ-JU-004** | 新代码一律使用 kaca_json | 编码规约文档落地；新增文件不再引入其它 JSON 库 |
| **REQ-JU-005** | `jsonvalue` 收缩为协议边界类型 | L3 插件内部业务 JSON 逻辑改用 kaca_json；`jsonvalue` 仅存在于 `ctx.invoke` 出入参转换处 |
| **REQ-JU-006** | 主流量 `stdx.encoding.json` 分批收敛 | 按模块分批迁移，每批通过全量单测与编译 |
| **REQ-JU-007** | YAML↔JSON 边界适配 | `yaml4cj.yaml.decode` 产出 stdx `JsonObject`，边界处提供转换适配并记录 |
| **REQ-JU-008** | ORM 层迁移作为独立课题评估 | 输出可行性结论（自建宏层 / 改造 crudgen），不承诺本轮落地 |
| **REQ-JU-009** | 禁止同文件两套 JsonValue 混用 | 若必须并存（过渡期），须显式别名（`JsonValue as StdJsonValue`）+ 注释说明边界 |
| **REQ-JU-010** | 试点验证 | 选 `long-running-task` 技能做 Phase 2 试点（39 个单测保护、21 文件、动机最直接） |

---

## 5. 非功能需求

| ID | 需求 | 说明 |
|---|---|---|
| **NFR-JU-001** | 可回滚 | 每批迁移独立可回滚，不留半迁移状态 |
| **NFR-JU-002** | 可验证 | 每批迁移后必须通过：编译（人工）+ 全量单测 + JSON 使用面统计复核 |
| **NFR-JU-003** | 不破坏上游 | 不改 vendored 库内部，保留上游合并能力 |
| **NFR-JU-004** | 不引入运行时回归 | kaca_json 为 static 库，链接方式须与 http_lib 保持一致的既有约定 |
| **NFR-JU-005** | 文档同步 | 规约、基线、迁移记录与本 spec 目录同步维护 |

---

## 6. 约束

| ID | 约束 | 影响 |
|---|---|---|
| **CON-JU-001** | 仓颉 SDK 内部 JSON 用法不可改 | 一方代码无法 100% 清除 stdx JSON |
| **CON-JU-002** | vendored 库（fountain/cordis/http_lib/activemq4cj 等）内部用法不可改 | 统计口径须区分一方/vendored |
| **CON-JU-003** | `json4cj` 与 `stdx.encoding.json` 同源（宏层↔DOM） | 二者须作为整体考虑，不能拆开迁移 |
| **CON-JU-004** | `ctx.invoke(service, method, args: Array<jsonvalue.JsonValue>)` 签名固定 | 插件侧无法单方面替换 jsonvalue；只能边界隔离 |
| **CON-JU-005** | `yaml4cj` 产出 stdx `JsonObject` | YAML 边界需适配层 |
| **CON-JU-006** | 编辑器内禁止运行 `cjpm build` | 编译由人工在独立 cmd 执行，AI 只做静态自检 |
| **CON-JU-007** | kaca_json 无类↔JSON 宏能力 | ORM/PO 层（83 文件）本轮不迁移 |

---

## 7. 验收标准（本 spec 本轮交付）

- [x] 产出四套库的完整盘点（含一方/vendored 分层统计）
- [x] 产出选型论证（含各候选否决理由）
- [x] 产出分阶段收敛路径（Phase 0~4）
- [x] 记录硬约束与风险缓解
- [ ] **（后续）** Phase 0 冻结护栏脚本落地
- [ ] **（后续）** 《JSON 库使用规约》文档落地
- [ ] **（后续）** Phase 2 试点（long-running-task）执行

---

## 8. 参考

- [`json-lib-inventory-and-unification-analysis.md`](./json-lib-inventory-and-unification-analysis.md) — 完整分析报告
- [`tasks.md`](./tasks.md) — 任务分解与进度
- `../http-lib-migration/http-lib-vs-stdx-analysis.md` — http_lib 替换 stdx 的原始论证
- `libs/kaca_json/README.md` — kaca_json 能力与测试证据
- `libs/json4cj/cjpm.toml` — json4cj 自述（"compile-time macro code generation"）
- `libs/cordis-cj/cordis_plugin/src/plugin_runtime.cj:115` — `ctx.invoke` 签名（jsonvalue 约束来源）
