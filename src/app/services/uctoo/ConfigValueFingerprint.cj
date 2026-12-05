/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import stdx.crypto.digest.SHA256
import stdx.encoding.hex.toHexString

/**
 * 配置声明值的单向指纹。
 *
 * ## 为什么需要指纹
 *
 * 敏感键的真值只存在于 `.env`（声明层），`config` 表里存的是掩码 `***`。
 * 于是「这个敏感键的值变了吗」这个问题没法靠比对表里的值回答 —— 前后都是 `***`。
 *
 * 解决办法是存一个**单向指纹**：真值的 SHA-256 十六进制串。
 *
 * - 变了 ⇒ 指纹变 ⇒ 能检测到变更，且全程不落明文；
 * - 没变 ⇒ 指纹不变 ⇒ 幂等同步不会无谓重写投影；
 * - 指纹不可逆 ⇒ 即使表被完整泄露，也推不出原始密钥。
 *
 * SHA-256 是标准化算法，换实现不改变摘要值。
 */
public class ConfigValueFingerprint {
    public init() {}

    /**
     * 计算字符串的 SHA-256 十六进制指纹（小写）。
     *
     * 参数:
     *   - value: 待计算的值（可以是敏感真值；结果不可逆）
     *
     * 返回:
     *   - String: 64 位十六进制串；计算失败返回空串
     */
    public static func sha256Hex(value: String): String {
        try {
            let sha = SHA256()
            sha.write(value.toArray())
            toHexString(sha.finish())
        } catch (e: Exception) {
            ""
        }
    }

    /**
     * 判断库中已存的指纹与当前真值是否一致 —— 变更检测的核心判定。
     *
     * ## 语义
     *
     * | 库内指纹 | 结论 |
     * |---|---|
     * | 有，且等于真值指纹 | **未变更** |
     * | 有，但与真值指纹不同 | **已变更** |
     * | 没有（存量行首次扫描） | **视为已变更** |
     *
     * 「没有 ⇒ 视为已变更」正是**存量指纹的补齐机制**：首次扫描会把该键重投影一次，
     * 由投影写入 `declared_hash`。因为投影走 `env_key` 幂等 upsert，
     * 补齐过程**不新增重复行**（REL-5）。
     *
     * ## 为什么不用时间戳
     *
     * 时间戳判定是「看起来像 LWW、实则名不副实」的经典缺陷
     * （对标 `ChangeDetector.cj:46`）：文件 mtime 与 DB 写入时间不在同一时钟域，
     * 精度也随文件系统与写入频率漂移。指纹是纯函数、同输入同输出、无时钟依赖。
     *
     * ⚠️ 本方法**绝不读取任何时间戳**（EARS-003-06 / G5）。
     *
     * 参数:
     *   - storedHash: 库内已存的指纹（`None` 表示尚未补齐）
     *   - value: 当前真值
     *
     * 返回:
     *   - Bool: 两者一致即为 true
     */
    public static func matches(storedHash: Option<String>, value: String): Bool {
        match (storedHash) {
            case Some(stored) =>
                if (stored.isEmpty()) {
                    return false
                }
                stored == sha256Hex(value)
            case None => false
        }
    }

    /**
     * `matches()` 的反面：真值指纹与库内指纹不一致（含库内尚无指纹）。
     *
     * 参数:
     *   - storedHash: 库内已存的指纹
     *   - value: 当前真值
     *
     * 返回:
     *   - Bool: 已变更即为 true
     */
    public static func hasChanged(storedHash: Option<String>, value: String): Bool {
        !matches(storedHash, value)
    }
}
