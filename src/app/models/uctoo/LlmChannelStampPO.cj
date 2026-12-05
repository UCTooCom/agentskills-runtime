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
 * LlmChannelStampPO —— 通道变更探测用的「窄行」（T042-H / P1）。
 *
 * 【用途】兜底轮询的第 1 级探测：只取 code + updated_at 两个窄列
 * （21 通道约 0.6 KB/轮），与内存里的「变更戳」比对。
 * 行集合与所有 updated_at 都没变 ⇒ 说明库里没有任何写入 ⇒ 直接返回，
 * **零快照重建、零日志、零宽表读取**。
 *
 * 【为什么 updated_at 能当变更信号】llm_channel 的**全部应用侧写路径**都会刷新
 * updated_at：新增 / 编辑 / 软删 / 恢复 / 设默认 / 启停 / 探活写回
 * （DAO 的每条 UPDATE 都带 updated_at = now）。新增与删除行由「行集合比对」兜住。
 * ⇒ 只要库里有写入，这个戳一定会变。
 *
 * 【唯一的盲区】手工 SQL 直接改值且不碰 updated_at。单实例部署下不存在这种操作；
 * 真需要时用管理端 `POST /reload` 强制刷新（走全量加载路径，不经本探测）。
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
 * 【宏的书写顺序】`@DataAssist[fields]` 必须写在 `@QueryMappersGenerator` **前面**
 * （即后者先展开）—— 这是 f_orm 对「复制实例成员 / 转 JsonValue」场景的硬性要求。
 */
@DataAssist[fields]
@QueryMappersGenerator["llm_channel"]
public class LlmChannelStampPO {
    @ORMField['code']
    public var code: String = ""

    @ORMField['updated_at']
    public var updatedAt: DateTime = DateTime.now()

    public init() {}
}
