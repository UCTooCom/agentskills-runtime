/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.model.channel

import magic.app.models.uctoo.{LlmChannelPO, LlmChannelSnapshotPO, LlmChannelStampPO}
import std.env.getVariable
import magic.utils.SecretCrypto
import std.collection.{HashMap, ArrayList}
import std.time.DateTime
import magic.log.LogUtils

/**
 * 通道快照（注册表内存态）。不可变，切换时整份替换（copy-on-write）。
 */
public struct ChannelSnapshot {
    public let code: String
    public let protocol: String
    public let baseUrl: String
    public let secretRef: String
    public let apiKey: String            // llm_channel.api_key 的密文（解密后才可用）
    public let displayName: String
    public let capabilities: String
    public let status: String
    public let isDefault: Bool
    public let defaultModel: String
    public let revision: Int64

    public init(code: String, protocol: String, baseUrl: String, secretRef: String, apiKey: String, displayName: String, capabilities: String, status: String, isDefault: Bool, defaultModel: String, revision: Int64) {
        this.code = code
        this.protocol = protocol
        this.baseUrl = baseUrl
        this.secretRef = secretRef
        this.apiKey = apiKey
        this.displayName = displayName
        this.capabilities = capabilities
        this.status = status
        this.isDefault = isDefault
        this.defaultModel = defaultModel
        this.revision = revision
    }

    /**
     * 逐字段内容比较（T042-H / P0-1）。
     *
     * 【为什么不直接写 `a == b`】不假设仓颉 struct 的相等性语义（是否逐字段比较取决于
     * 编译器实现），显式写出来最保险；将来给 struct 加字段时，这里会显式提醒要同步维护。
     *
     * 【为什么不能用 detectConfigChanges 的指纹当判据】那个指纹只覆盖
     * base_url / secret_ref / api_key / default_model 四项 —— display_name /
     * capabilities / status / is_default 变了指纹不变，会漏判。
     */
    public func sameAs(other: ChannelSnapshot): Bool {
        this.code == other.code &&
        this.protocol == other.protocol &&
        this.baseUrl == other.baseUrl &&
        this.secretRef == other.secretRef &&
        this.apiKey == other.apiKey &&
        this.displayName == other.displayName &&
        this.capabilities == other.capabilities &&
        this.status == other.status &&
        this.isDefault == other.isDefault &&
        this.defaultModel == other.defaultModel &&
        this.revision == other.revision
    }
}

/**
 * ChannelRegistry — 运行时通道注册表。
 *
 * 设计（design.md §2/§4）：
 * - 真相在 llm_channel 表；DB 不可用退化为「内置种子」（双驱动兜底，REQ-DMC-017 V7）。
 * - 内存快照 + revision 比对；热路径零 DB 查询。
 * - 切换不是「改 HashMap」而是「换指针」（rebuild 整份替换），并发读无锁。
 *
 * T042-H（本轮）：把「每 2 秒全表重读 + 恒重建 + 恒打 INFO」改成
 * 「5 分钟兜底轮询 + 两级探测（窄列变更戳 → 全量快照）+ 内容无变化不换指针不打日志」。
 */
public class ChannelRegistry {
    private static let INSTANCE = ChannelRegistry()
    public static func shared(): ChannelRegistry {
        INSTANCE
    }

    // T011：订阅通道变更事件，写操作后即时 refresh（原子换快照，满足 V1 ≤5s 生效）
    public init() {
        ChannelEventBus.shared().subscribe({ ev =>
            try {
                let loaded = this.refresh()
                if (loaded) {
                    LogUtils.info("ChannelRegistry refreshed by ChannelChanged event (code=${ev.channelCode})")
                } else {
                    LogUtils.warn("ChannelRegistry refresh on event: DB 不可用/无通道，保持当前快照（code=${ev.channelCode}）")
                }
            } catch (e: Exception) {
                LogUtils.error("ChannelRegistry refresh on event failed: ${e.message}")
            }
        })
    }

    private var snapshot: HashMap<String, ChannelSnapshot> = HashMap<String, ChannelSnapshot>()
    private var defaultCode: String = ""
    private var loadedRevision: Int64 = 0
    /** 快照最后一次**内容变更**的时间（内容没变就不更新）。 */
    private var loadedAt: DateTime = DateTime.now()
    /**
     * 「影响可用性」的配置指纹（T042-E-①/②）。
     *
     * 只记 base_url / secret_ref / api_key / default_model 四项 —— 这四项变了才可能
     * 让通道从「能用」变成「不能用」。display_name / capabilities / priority 之类
     * 不影响探活结论，改了不该触发一次 HTTP 探测。
     */
    private var probeFingerprints: HashMap<String, String> = HashMap<String, String>()
    /**
     * 「变更戳」基线（T042-H / P1 第 1 级）：code → updated_at 的字符串形式。
     *
     * 由全量快照读取时顺带刷新；兜底轮询每轮拿窄行（code + updated_at）与它比对，
     * 全部一致 ⇒ 库里没发生任何写入 ⇒ 直接跳过全量读取与快照重建。
     */
    private var loadedStamps: HashMap<String, String> = HashMap<String, String>()

    /**
     * 启动加载：优先从 DB（llm_channel）加载；为空则退化为内置种子。
     * 返回 true=成功从 DB 加载，false=退化种子。
     */
    public func load(): Bool {
        let (loaded, _) = this.loadFromDb(true)
        loaded
    }

    /**
     * 热刷新：重新加载并整份替换快照（原子替换，copy-on-write）。
     *
     * 【与 refreshIfChanged 的分工】本方法**强制**全量重读，不做变更戳预筛 ——
     * 事件总线（管理端写操作后）与管理 API `POST /reload` 走这条，语义是「立刻同步」。
     * 运行期的低频兜底轮询走 `refreshIfChanged()`（两级探测）。
     */
    public func refresh(): Bool {
        let (loaded, _) = this.loadFromDb(false)
        loaded
    }

    /**
     * 两级探测刷新（T042-H / P1）—— 运行期兜底轮询的入口。
     *
     * 第 1 级（轻量）：只读 `code + updated_at`（21 通道 ≈ 0.6 KB/轮），
     *   与内存里的变更戳基线比对；行集合与所有戳都没变 ⇒ 直接返回，
     *   **零全表读取、零快照重建、零日志**。
     * 第 2 级（全量）：第 1 级判定有变化 ⇒ 才读 12 列快照行，逐字段比较内容；
     *   内容也没变（典型：探活只刷了 updated_at）⇒ 只更新变更戳，不换快照、不打 INFO。
     *
     * 返回 true = 本轮快照内容真的变了。
     *
     * 【为什么 updated_at 够用】`llm_channel.updated_at` 是 NOT NULL，且**全部应用侧
     * 写路径都会刷新它**（管理端 CRUD / 动态端点 / 探活写回 / 设默认 / 软删），
     * 新增与删除行由「行集合比对」兜住 ⇒ 只要库里有写入，这个戳一定会变。
     * 唯一盲区＝手工 SQL 直接改值且不碰 updated_at（已确认单实例部署、无手工改库）；
     * 真需要时用管理 API `POST /reload` 强制刷新（走全量路径，不经本探测）。
     */
    public func refreshIfChanged(): Bool {
        var changed = false
        try {
            match (ChannelService.shared().listChannelStampRows()) {
                case Some(stamps) =>
                    if (!this.sameStamps(stamps)) {
                        let (loaded, snapshotChanged) = this.loadFromDb(false)
                        if (loaded) {
                            changed = snapshotChanged
                        }
                    }
                case None =>
                    LogUtils.warn("ChannelRegistry.refreshIfChanged: 变更戳查询失败（DB 不可用），保持当前快照")
            }
        } catch (e: Exception) {
            LogUtils.warn("ChannelRegistry.refreshIfChanged 异常：${e.message}")
        }
        changed
    }

    /**
     * 从 DB 装载快照的统一实现（T042-H）。
     *
     * @param allowSeedFallback true = DB 空/不可用时退化为内置种子（**仅启动期**用）；
     *        false = 保持当前快照不动（运行期用，避免一次 DB 抖动把线上快照冲成种子）。
     *
     * 返回 (是否从 DB 读到数据, 快照内容是否发生变化)。
     */
    private func loadFromDb(allowSeedFallback: Bool): (Bool, Bool) {
        match (ChannelService.shared().listChannelSnapshotRows()) {
            case Some(rows) =>
                if (rows.size > 0) {
                    // T042-E-①/②：配置指纹变化 ⇒ 立刻探一次受影响的通道。
                    //
                    // 【为什么必须落在装载路径】这是唯一能覆盖「所有改配置路径」的位置 ——
                    // 标准 CRUD（crudgen 生成区）、crudweb、agent 工具、外部直接改库，
                    // 最终都会走到这里。挂在某个调用点上会漏；挂进生成区会被重新生成覆盖。
                    //
                    // 【顺序要求】必须先换快照再探活：探活要用新配置（resolveSecret 读的是
                    // 内存快照），快照没换之前探的还是旧 key。
                    let changedCodes = this.detectConfigChanges(rows)
                    let changed = this.applySnapshots(this.toSnapshots(rows))
                    this.rememberStamps(rows)
                    if (changed) {
                        this.probeChangedChannels(changedCodes)
                        LogUtils.info("ChannelRegistry.load: 从 DB 加载 ${this.snapshot.size} 个通道，默认=${this.defaultCode}")
                    } else {
                        // P0-1：内容没变 ⇒ 不换指针、不打 INFO（原来每轮都打，日均 43,200 行噪音）。
                        LogUtils.debug("ChannelRegistry.load: 快照内容无变化，跳过重建与探活")
                    }
                    return (true, changed)
                }
                // 库里确实没有通道：把变更戳基线也清空，避免下一轮仍按「有变化」反复走全量。
                this.loadedStamps = HashMap<String, String>()
                LogUtils.warn("ChannelRegistry.load: DB 无通道")
            case None =>
                LogUtils.warn("ChannelRegistry.load: DB 读取通道失败")
        }
        if (allowSeedFallback) {
            LogUtils.warn("ChannelRegistry.load: DB 无通道或不可用，退化为内置种子")
            let seedChanged = this.applySnapshots(this.seedSnapshots())
            return (false, seedChanged)
        }
        // 运行期：宁可保持旧快照，也不把线上通道冲成内置种子。
        LogUtils.warn("ChannelRegistry.load: DB 不可用/无通道，保持当前快照不变")
        (false, false)
    }

    /**
     * 第 1 级判据：行集合与每个通道的 updated_at 是否都没变。
     */
    private func sameStamps(stamps: ArrayList<LlmChannelStampPO>): Bool {
        if (stamps.size != this.loadedStamps.size) {
            return false
        }
        for (row in stamps) {
            let current = row.updatedAt.toString()
            // 基线里没有这个 code ⇒ 说明是新增行（行集合大小相同只能是「增一个删一个」，
            // 那种情况下面另一个 code 也会对不上）⇒ 判定为有变化。
            let old = this.loadedStamps.get(row.code) ?? ""
            if (old != current) {
                return false
            }
        }
        return true
    }

    /**
     * 记录本轮的变更戳基线（第 1 级探测用）。
     * 全量快照行自带 updated_at ⇒ 顺带刷新，不额外发一次查询。
     */
    private func rememberStamps(rows: ArrayList<LlmChannelSnapshotPO>): Unit {
        let stamps = HashMap<String, String>()
        for (row in rows) {
            stamps.add(row.code, row.updatedAt.toString())
        }
        this.loadedStamps = stamps
    }

    /**
     * 检测「影响可用性」的配置是否变化，返回发生变化的通道 code 列表。
     *
     * 首次见到某个通道（新增）也算变化 —— 启动时首轮加载会把全部通道报为变化，
     * 正好等价于「启动时全量校正一次健康快照」。
     */
    private func detectConfigChanges(rows: ArrayList<LlmChannelSnapshotPO>): ArrayList<String> {
        let changed = ArrayList<String>()
        let newFingerprints = HashMap<String, String>()
        for (row in rows) {
            let code = row.code
            let fp = this.fingerprintOf(row)
            newFingerprints.add(code, fp)
            let oldFp = this.probeFingerprints.get(code)
            let isChanged = match (oldFp) {
                case Some(prev) => prev != fp
                case None => true
            }
            if (isChanged) {
                changed.add(code)
            }
        }
        // 整体替换（copy-on-write），避免逐键增删
        this.probeFingerprints = newFingerprints
        return changed
    }

    /**
     * 计算单个通道的「可用性配置指纹」。
     *
     * 只取 base_url / secret_ref / api_key（密文）/ default_model 四项：
     * 这四项变了才可能让通道从「能用」变「不能用」。
     * api_key 用**密文**比较即可 —— 密文每次重新加密都会变，正好等价于「key 被改过」。
     */
    private func fingerprintOf(row: LlmChannelSnapshotPO): String {
        let base = this.str(row.baseUrl)
        let secretRefText = this.str(row.secretRef)
        let apiKeyText = this.str(row.apiKey)
        let modelText = this.str(row.defaultModel)
        return "${base}|${secretRefText}|${apiKeyText}|${modelText}"
    }

    /**
     * 对配置发生变化的通道立刻探一次（T042-E-①/②）。
     *
     * 【为什么必须立刻探】探活周期已降到 1 小时（`CHANNEL_PROBE_INTERVAL_SEC`），
     * 只作低频兜底。「用户刚改完 key，到底能不能用」不能等一小时才有答案 ——
     * 配置变更是唯一真正会改变通道可用性的时刻，此刻验一次最准、也最省。
     *
     * 异步执行，不阻塞装载路径（兜底轮询不能被一次 HTTP 探测拖住）。
     *
     * 【为什么在这里 spawn，而不是直接调 ChannelProbe 的全量/单通道入口】
     * `load()` 处在 **ChannelRegistry 自身静态初始化的可达链**上：
     * `INSTANCE = ChannelRegistry()` → `init()` 里 subscribe 的事件回调 → `refresh()` → `load()`。
     * 若这里再调 `ChannelProbe` 里会经 `ChannelRegistry.shared()` 取凭证的入口，
     * 链就回到了 `INSTANCE` 本身 —— 编译器直接报
     * `global/static variable 'INSTANCE' is used before initialization during initializing 'INSTANCE'`。
     * ⇒ 改为由本类（实例方法）解出凭证后交给 `ChannelProbe.probeWithCredentials`，断开自引用。
     */
    private func probeChangedChannels(codes: ArrayList<String>): Unit {
        if (codes.isEmpty()) {
            return
        }
        // 闭包不能捕获可变局部变量 ⇒ 目标列表固化成 let 再进 spawn
        let targets = codes
        spawn {
            try {
                for (code in targets) {
                    this.probeChannelByCode(code)
                }
            } catch (e: Exception) {
                LogUtils.error("ChannelRegistry.probeChangedChannels 失败：${e.message}")
            }
        }
    }

    /**
     * 探活单个通道（T042-E-①/② 的执行端）。
     *
     * 【凭证从内存快照解析】用 `this.resolveSecret` / `this.resolveBaseUrl`（实例方法，读
     * `this.snapshot` 字段），**不**经 `ChannelRegistry.shared()` —— 见 `probeChangedChannels`
     * 的注释：那样会形成静态初始化自引用，编译期直接报错。
     * 附带好处：后台线程不需要再查全表，凭证直接来自刚 rebuild 好的内存快照。
     */
    private func probeChannelByCode(code: String): Unit {
        if (code.isEmpty()) {
            return
        }
        let snapOpt = this.snapshot.get(code)
        if (snapOpt.isNone()) {
            return
        }
        let snap = snapOpt.getOrThrow()
        if (snap.status == "disabled") {
            return
        }
        let baseUrl = this.resolveBaseUrl(code)
        let apiKey = this.resolveSecret(code)
        ChannelProbe.shared().probeWithCredentials(code, baseUrl, apiKey, snap.defaultModel)
    }

    /**
     * DB 快照行 → 内存快照。
     */
    private func toSnapshots(rows: ArrayList<LlmChannelSnapshotPO>): ArrayList<ChannelSnapshot> {
        let list = ArrayList<ChannelSnapshot>()
        for (row in rows) {
            list.add(ChannelSnapshot(
                row.code,
                row.protocol,
                this.str(row.baseUrl),
                this.str(row.secretRef),
                this.str(row.apiKey),
                this.str(row.displayName),
                row.capabilities,
                row.status,
                row.isDefault,
                this.str(row.defaultModel),
                row.revision
            ))
        }
        return list
    }

    /**
     * 内置种子 → 内存快照（DB 不可用时的兜底）。
     */
    private func seedSnapshots(): ArrayList<ChannelSnapshot> {
        let list = ArrayList<ChannelSnapshot>()
        for (po in buildSeedChannels()) {
            list.add(ChannelSnapshot(
                po.code,
                po.protocol,
                this.str(po.baseUrl),
                this.str(po.secretRef),
                this.str(po.apiKey),
                this.str(po.displayName),
                po.capabilities,
                po.status,
                po.isDefault,
                this.str(po.defaultModel),
                po.revision
            ))
        }
        return list
    }

    /**
     * 整份替换快照（copy-on-write）——**仅在内容真的变了时才换指针**（T042-H / P0-1）。
     *
     * 返回 true = 快照内容发生变化（已换指针）；false = 内容完全一致（什么都没动）。
     */
    private func applySnapshots(next: ArrayList<ChannelSnapshot>): Bool {
        let map = HashMap<String, ChannelSnapshot>()
        var def = ""
        var maxRev: Int64 = 0
        for (s in next) {
            map.add(s.code, s)
            if (s.isDefault) {
                def = s.code
            }
            if (s.revision > maxRev) {
                maxRev = s.revision
            }
        }
        if (this.snapshotEquals(map, def)) {
            return false
        }
        this.snapshot = map
        this.defaultCode = def
        this.loadedRevision = maxRev
        this.loadedAt = DateTime.now()
        return true
    }

    /**
     * 当前快照与候选快照的内容是否完全一致（逐通道逐字段比较）。
     *
     * 【判据为什么不用指纹】指纹只覆盖 4 个字段，display_name / capabilities / status /
     * is_default 变了指纹不变 ⇒ 会漏判。
     */
    private func snapshotEquals(candidate: HashMap<String, ChannelSnapshot>, candidateDefault: String): Bool {
        if (this.snapshot.size != candidate.size) {
            return false
        }
        if (this.defaultCode != candidateDefault) {
            return false
        }
        for ((code, s) in candidate) {
            let oldOpt = this.snapshot.get(code)
            if (oldOpt.isNone()) {
                return false
            }
            let old = oldOpt.getOrThrow()
            if (!old.sameAs(s)) {
                return false
            }
        }
        return true
    }

    // ==================== 查询（热路径，零 DB） ====================

    public func getChannel(code: String): Option<ChannelSnapshot> {
        snapshot.get(code)
    }

    public func getDefault(): Option<ChannelSnapshot> {
        if (defaultCode == "") {
            return None<ChannelSnapshot>
        }
        return snapshot.get(defaultCode)
    }

    public func getDefaultCode(): String {
        defaultCode
    }

    public func listSnapshots(): ArrayList<ChannelSnapshot> {
        let list = ArrayList<ChannelSnapshot>()
        for (v in snapshot.values()) {
            list.add(v)
        }
        return list
    }

    public func isLoaded(): Bool {
        snapshot.size > 0
    }

    public func currentRevision(): Int64 {
        loadedRevision
    }

    public func loadedAtTime(): DateTime {
        loadedAt
    }

    // ==================== 凭证解析（host.secret 简化版，MVP） ====================

    /**
     * 解析通道 base_url：目前种子/UI 直接存字面量 URL，原样返回；
     * 若未来存 `env:VAR` 形式，在此展开。
     */
    public func resolveBaseUrl(code: String): String {
        if (let Some(snap) <- snapshot.get(code)) {
            return snap.baseUrl
        }
        return ""
    }

    /**
     * 解析通道密钥（真相源：llm_channel 表，加密存储）。
     * 优先级：① DB 内加密 api_key（SecretCrypto 解密出明文）→ ② secret_ref=env:VAR（读进程环境变量，
     *   兼容旧数据 / 逃生舱）→ ③ 均为空则返回空（通道未配置密钥）。
     * 所有消费者（AdapterFactory / cordis_host_services / channel_probe）统一经此入口，改一处即全局生效。
     */
    public func resolveSecret(code: String): String {
        if (let Some(snap) <- snapshot.get(code)) {
            // ① 优先：DB 内加密存储的 api_key（解密后即为明文）
            if (!snap.apiKey.isEmpty()) {
                let plain = SecretCrypto.decrypt(snap.apiKey)
                if (!plain.isEmpty()) {
                    return plain
                }
                LogUtils.warn("ChannelRegistry.resolveSecret(${code})", "api_key 解密失败（密钥错误或主密钥不匹配），回退 secret_ref")
            }
            // ② 兼容旧数据：secret_ref = env:VAR
            let ref = snap.secretRef
            if (ref.startsWith("env:")) {
                let parts = ref.split(":")
                let varName = if (parts.size == 2) { parts[1] } else { "" }
                return getVariable(varName) ?? ""
            }
            // ③ 未配置
            return ""
        }
        return ""
    }

    private func str(o: Option<String>): String {
        if (let Some(v) <- o) {
            v
        } else {
            ""
        }
    }
}
