/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import f_orm.SqlExecutor
import std.time.DateTime

/**
 * Service 层手写 SQL 的参数绑定辅助。
 *
 * 为什么不直接用 `executor.arg(value)`：
 * `arg()` 是 `RootDAO` 接口的**默认方法**（声明在 `f_orm.RootDAO`，无 `public`），
 * 本工程的用法是 DAO 接口内部裸调 `arg(...)`。Service 层持有的是 `SqlExecutor` 实例，
 * 经实例调用 `executor.arg(...)` 在 cjc 1.1.3 下解析为
 * `no matching function declaration for function call 'arg'`（system-config-sync-v1
 * 第二轮编译实测，ConfigProjectionWriter 34 处 + ConfigWriteMetadata 1 处）。
 *
 * `SqlExecutor.add(value)` 才是 public API（工程内 `lrt_host_executor.cj` /
 * `PermissionUtils.cj` / `AgentMessagesService.cj` 均以此绑定参数）。
 * 本函数族把「按序 add 参数 + 产出 `?` 占位符」合成一步，使 SQL 模板可以继续用
 * 字符串插值书写，同时保证参数入列顺序与占位符出现顺序严格一致。
 *
 * 每个类型单独重载而不合并成 `add(arg: Any)`：`SqlExecutor.add(Any)` 内部对
 * `ToString` 分支走泛型 `add<ToString>`，对 `Option<T>` 会产生错误的绑定形态。
 */

public func sqlBind(executor: SqlExecutor, value: String): String {
    executor.add(value)
    '?'
}

public func sqlBind(executor: SqlExecutor, value: Option<String>): String {
    executor.add(value)
    '?'
}

public func sqlBind(executor: SqlExecutor, value: Int32): String {
    executor.add(value)
    '?'
}

public func sqlBind(executor: SqlExecutor, value: Option<Int32>): String {
    executor.add(value)
    '?'
}

public func sqlBind(executor: SqlExecutor, value: Bool): String {
    executor.add(value)
    '?'
}

public func sqlBind(executor: SqlExecutor, value: Option<Bool>): String {
    executor.add(value)
    '?'
}

public func sqlBind(executor: SqlExecutor, value: DateTime): String {
    executor.add(value)
    '?'
}
