/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import std.collection.ArrayList
import f_orm.*
import magic.log.LogUtils

/**
 * 配置项的**写入元数据**（环节① 校验所需的三项）。
 *
 * ## 承载哪三项
 *
 * | 字段 | 库列 | 用途 |
 * |---|---|---|
 * | `configType` | `config.config_type` | 值类型校验（string/int/bool/url/password/path/json） |
 * | `validationRule` | `config.validation_rule` | 附加校验规则（如 `port:1-65535`） |
 * | `editable` | `config.editable` | 是否允许被写入（`false` ⇒ 40901） |
 *
 * ## 为什么单独读而不是复用 `ConfigPO`
 *
 * `ConfigPO` 是 crudgen 的生成产物，`//#region AutoCreateCode` 内的字段会在
 * 重生成时被覆盖。三态列（`declared_value` / `effective_value` /
 * `pending_restart` / `declared_hash`）要等 T-003 的 DDL 落地 + crudgen 重生成后
 * 才进 `ConfigPO`，若把环节① 的校验挂在 `ConfigPO` 上，会被生成节奏卡住。
 *
 * 故本类走原生 SQL 读**既有列**（`config_type` / `validation_rule` / `editable`
 * 三列在 `sql/uctooDB.sql` 中早已存在），不依赖任何新增 DDL，
 * 也不受 crudgen 重生成影响。
 */
public class ConfigWriteMetadata {
    /** 值类型；缺省 `string`（design §3.1.2 环节①）。 */
    public var configType: String = "string"
    /** 附加校验规则；`None` 表示无规则（跳过规则校验）。 */
    public var validationRule: Option<String> = None<String>
    /** 是否可写；`false` 时任何写入入口都应返回 40901。 */
    public var editable: Bool = true

    public init() {}
}

/**
 * 读取 `config` 表中某个 `env_key` 的写入元数据。
 *
 * ## 缺省口径（design §3.1.2 环节①）
 *
 * - 库中**没有**该 `env_key` 的行（新键）⇒ 返回 `None`：
 *   调用方按「`configType='string'`、无校验规则、可写」处理；
 * - 行存在但 `config_type` 为 NULL ⇒ 同样按 `string` 处理；
 * - 行存在但 `editable` 为 NULL ⇒ 按 `true` 处理（存量行未回填时的兼容口径）。
 *
 * ## 软删行不参与判定
 *
 * 查询带 `deleted_at is null`：被 `Gateway.unset()` 软删的键视为「不存在」，
 * 重新写入时按新键处理（由 `ConfigProjectionWriter.upsert()` 复活该行）。
 *
 * @param envKey `.env` 键名
 * @return 该键的写入元数据；库中无对应行时返回 `None`
 */
public func loadConfigWriteMetadata(envKey: String): Option<ConfigWriteMetadata> {
    try {
        let executor = ORM.executor()
        let rows = executor.setSql('''
            select coalesce(config_type, '') as config_type,
                   coalesce(validation_rule, '') as validation_rule,
                   coalesce(editable, true) as editable
            from config
            where env_key = ${sqlBind(executor, envKey)} and deleted_at is null
            limit 1
        ''').mapList()

        for (row in rows) {
            let metadata = ConfigWriteMetadata()
            let configType = readMetadataText(row.get("config_type"))
            if (!configType.isEmpty()) {
                metadata.configType = configType
            }
            let rule = readMetadataText(row.get("validation_rule"))
            if (!rule.isEmpty()) {
                metadata.validationRule = Some(rule)
            }
            metadata.editable = readMetadataBool(row.get("editable"))
            return Some(metadata)
        }
        None<ConfigWriteMetadata>
    } catch (e: Exception) {
        // 读不到元数据不等于「禁止写入」：降级为无规则校验，
        // 避免一次 DB 抖动把全部配置写入都堵死。
        LogUtils.error("ConfigWriteMetadata", "Failed to load metadata for ${envKey}: ${e.message}")
        None<ConfigWriteMetadata>
    }
}

/**
 * 把 `mapList()` 返回的 `Any` 值转成字符串。
 *
 * 列可能是可空的（驱动按 `Option<String>` 回填），故两种形态都要认。
 *
 * @param value map 取出的值
 * @return 字符串形态；无法识别时返回空串
 */
private func readMetadataText(value: Option<Any>): String {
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

/**
 * 把 `mapList()` 返回的 `Any` 值转成布尔。
 *
 * PostgreSQL 的 `boolean` 列可能被驱动回填为 `Bool` 或 `Option<Bool>`，
 * 两种形态都要认；无法识别时返回 `true`（不因读不出就堵死写入）。
 *
 * @param value map 取出的值
 * @return 布尔形态；无法识别时返回 `true`
 */
private func readMetadataBool(value: Option<Any>): Bool {
    match (value) {
        case Some(raw) =>
            match (raw) {
                case b: Bool => b
                case o: Option<Bool> =>
                    match (o) {
                        case Some(b) => b
                        case None => true
                    }
                case _ => true
            }
        case None => true
    }
}
