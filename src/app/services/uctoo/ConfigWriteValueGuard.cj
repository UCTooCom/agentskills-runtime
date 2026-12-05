/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import f_orm.*
import magic.log.LogUtils

/**
 * 配置写入的**空值守卫** —— 「提交空串」与「没提交值」必须分清。
 *
 * ## 要防的破坏
 *
 * `.env` 是配置真值的唯一归属。一旦某个键被写成空串，
 * 敏感键的真值就**永久丢失**（`config` 表里只剩掩码 `***`，没有任何地方还留着原文）。
 * 而「清空一个配置项」本来有正规入口（管理页删除 / `config unset`），
 * 走删除即可，不需要靠「写空串」实现。
 *
 * ## 两种「没有值」的区别
 *
 * | 情形 | 含义 | 处置 |
 * |---|---|---|
 * | **值没提交**（`None`） | 调用方根本没给这个字段 | 不动 `.env`，只改元数据 |
 * | **值被清空**（空串） | 调用方显式提交了空值 | 若该键当前**有真实值** ⇒ 拒绝 |
 *
 * 本守卫只管第二种：第一种由调用方用 `Option` 表达，不进本层。
 *
 * ## 为什么是「唯一判定点」
 *
 * 修复前有两条入口对同一件事给出不同答案：
 *
 * - 管理页 `/config/edit` 清空值 ⇒ 被 `CONFIG_VALUE_EMPTY` 拦住；
 * - 直调 `POST /config/key/:key` 提交 `{"value": ""}` ⇒ HTTP 200 放行，
 *   `.env` 真值被抹成空串。
 *
 * 根因是判定规则散落在 Service 的某个方法里，而不是收在写入门上。
 * 现在规则只有一份（`rejectEmptyConfigValue`），
 * Gateway 与 Service 都调它 —— 两入口的结论与错误码必然一致。
 *
 * ## 「当前有真实值」看哪一份
 *
 * 声明层（`.env`）是唯一真值归属，但**历史行**可能只有表里有值、
 * `.env` 里没有对应键行（Gateway 之前的存量数据）。所以两处都要看：
 *
 * - `.env` 声明值 → 由 `ConfigWriteGateway` 在环节① 读取；
 * - `config` 表展示值 → 由 `loadConfigStoredValue()` 读取
 *   （敏感键在表里是 `***`，同样算「有值」—— 这正是最不能被写空的一类）。
 */

/**
 * 判定「提交空串是否应当被拒绝」。
 *
 * 唯一判定点：Gateway（声明层口径）与 Service（展示投影口径）都调本函数。
 *
 * @param incoming 本次提交的值
 * @param stored 该键当前已存在的值（`.env` 声明值或 `config` 表展示值）
 * @return `None` 表示放行；`Some(reason)` 表示拒绝，`reason` 已含 `CONFIG_VALUE_EMPTY` 标记
 */
public func rejectEmptyConfigValue(incoming: String, stored: String): Option<String> {
    // 提交了非空值 ⇒ 与本守卫无关。
    if (!incoming.isEmpty()) {
        return None<String>
    }
    // 提交空串，但该键本来就没有值 ⇒ 无从破坏，放行。
    if (stored.isEmpty()) {
        return None<String>
    }
    Some("CONFIG_VALUE_EMPTY: 配置值不能为空（如需清空该配置项，请删除它）")
}

/**
 * 读 `config` 表中某个 `env_key` 的展示值。
 *
 * ## 口径
 *
 * - 行不存在 / 已软删 ⇒ 空串（视同「本来就没有值」）；
 * - `value` 列为 NULL ⇒ 空串；
 * - 敏感键在表里存的是掩码 `***` ⇒ 原样返回（非空 ⇒ 视同「有值」，
 *   这正是敏感键最需要防「写空」的一类）。
 *
 * 读不到（DB 抖动）时**返回空串而不是报错** —— 守卫的判据是
 * 「有值才拦」，读不到就退化成「不拦」，宁可放过一次也不能因为一次 DB 抖动
 * 把所有配置写入都堵死（与 `loadConfigWriteMetadata` 的降级口径一致）。
 *
 * @param envKey `.env` 键名
 * @return 展示值；读不到时为空串
 */
public func loadConfigStoredValue(envKey: String): String {
    try {
        let executor = ORM.executor()
        let rows = executor.setSql('''
            select coalesce(value, '') as value
            from config
            where env_key = ${sqlBind(executor, envKey)} and deleted_at is null
            limit 1
        ''').mapList()

        for (row in rows) {
            return readConfigValueText(row.get("value"))
        }
        ""
    } catch (e: Exception) {
        LogUtils.error("ConfigWriteValueGuard", "Failed to load stored value for ${envKey}: ${e.message}")
        ""
    }
}

/**
 * 把 `mapList()` 返回的 `Any` 值转成字符串。
 *
 * 列可空（驱动可能按 `Option<String>` 回填），故两种形态都要认。
 *
 * @param value map 取出的值
 * @return 字符串形态；无法识别时返回空串
 */
private func readConfigValueText(value: Option<Any>): String {
    match (value) {
        case Some(raw) =>
            match (raw) {
                case s: String => s
                case o: Option<String> =>
                    match (o) {
                        case Some(s) => s
                        case None => ""
                    }
                case _ => ""
            }
        case None => ""
    }
}
