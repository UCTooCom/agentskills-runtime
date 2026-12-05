/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.models.uctoo

import std.time.DateTime
import f_orm.macros.{QueryMappersGenerator, ORMField}
import f_data.macros.DataAssist
import f_data.{ObjectData, Data, DataConversionFlag, ObjectFields, MutableField, DataObject, f_data_tryFromData}
import f_orm.*

/**
 * LlmChannelSnapshotPO —— 通道注册表快照专用的轻量行（T042-H / P0-2）。
 *
 * 【为什么不能复用 LlmChannelPO】`llm_channel` 共 21 列，其中 `health` / `config` /
 * `scopes` / `capabilities` 四个 jsonb 列是大头（实测整行 ≈ 9 KB）。而注册表快照
 * 真正用到的只有 11 个字段。麻烦在于 f_orm 的行映射规则是「**非空字段缺列即抛**」——
 * `QueryMappersGenerator` 给非空字段生成的 putter 会对 None 调 `getOrThrow`，
 * 于是「用 LlmChannelPO 只 SELECT 11 列」会在运行时抛 ORMException。
 * 而这 4 个 jsonb 列在 LlmChannelPO 里都是**非空 String**，一个字节都省不掉。
 * ⇒ 只能另建本轻量行（字段全部对齐 DDL 的可空性），这是 P0-2 成立的前提。
 *
 * 【每个字段必须显式写 @ORMField —— 这是 f_orm 的硬约束，不是风格问题】
 * `QueryMappersGenerator` 把成员映射表拼成 `[` + props段 + `,` + vars段 + `]`：
 * - props 段只收 `public mut prop` 形态的成员（`extractMutProps` 要求 PropDecl
 *   且 public 且带 `mut` 修饰符）；
 * - vars 段收剩下的 `public var` 成员。
 * 而 `@ORMField` 宏的唯一作用，就是把 `public var x: T` 改写成
 * `private var _x_: T` + `public mut prop x { get/set }` —— 也就是把成员**搬进 props 段**。
 * 若一个字段不写 `@ORMField`：`public var` 留在 vars 段、props 段却可能为空，
 * 宏就会拼出 `let mappers =[,` —— **解析期语法错误，整个包编译不过**。
 * ⇒ 手写 PO 的每个字段都必须带 `@ORMField`，且列名要与 DAO 的 SELECT 列表逐列对齐。
 *
 * 【列名与 SELECT 的对齐】本 PO 的 12 个列名（code / protocol / base_url / secret_ref /
 * api_key / display_name / capabilities / status / is_default / default_model /
 * revision / updated_at）与 `LlmChannelDAO.findAllModelChannelSnapshotRows()` 的
 * SELECT 列表严格一一对应，**改动时必须两边同步**，否则非空字段缺列会在运行时抛
 * ORMException（缺列即抛，不是静默跳过）。
 *
 * 【nullability 必须与 DDL 对齐】DDL 里可空的列（base_url / secret_ref / api_key /
 * display_name / default_model）在 PO 里必须是 `Option<T>`；DDL 里 NOT NULL 的列
 * （code / protocol / capabilities / status / is_default / revision / updated_at）
 * 必须是裸类型。写反了要么编译不过，要么运行时报错。
 *
 * 【为什么带 updated_at】第 2 级全量读取时顺手把「变更戳」基线一起刷新，
 * 省掉一次额外的窄列查询（P1 的第 1 级探测专用 LlmChannelStampPO）。
 *
 * 【宏的书写顺序】`@DataAssist[fields]` 必须写在 `@QueryMappersGenerator` **前面**
 * （即后者先展开）—— 这是 f_orm 对「复制实例成员 / 转 JsonValue」场景的硬性要求，
 * 本文件的成员类型组合与 LlmChannelPO 完全同构，已验证可编译。
 *
 * 【手写文件不会被覆盖】本文件**不在** crudgen 生成区（无 `//#region AutoCreateCode`），
 * crudgen/crudweb 重生成 `LlmChannelPO` 不会碰它。
 */
@DataAssist[fields]
@QueryMappersGenerator["llm_channel"]
public class LlmChannelSnapshotPO {
    @ORMField['code']
    public var code: String = ""

    @ORMField['protocol']
    public var protocol: String = ""

    @ORMField['base_url']
    public var baseUrl: Option<String> = None<String>

    @ORMField['secret_ref']
    public var secretRef: Option<String> = None<String>

    @ORMField['api_key']
    public var apiKey: Option<String> = None<String>

    @ORMField['display_name']
    public var displayName: Option<String> = None<String>

    @ORMField['capabilities']
    public var capabilities: String = ""

    @ORMField['status']
    public var status: String = ""

    @ORMField['is_default']
    public var isDefault: Bool = false

    @ORMField['default_model']
    public var defaultModel: Option<String> = None<String>

    @ORMField['revision']
    public var revision: Int64 = 0

    @ORMField['updated_at']
    public var updatedAt: DateTime = DateTime.now()

    public init() {}
}
