package magic.app.core.response

public class APIResponse<T> {
    public var data: T
    public var currentPage: Int32 = 0
    public var totalCount: Int64 = 0
    public var totalPage: Int32 = 0
    
    public init(data: T) {
        this.data = data
    }
    
    public init(
        data: T,
        currentPage: Int32,
        totalCount: Int64,
        totalPage: Int32
    ) {
        this.data = data
        this.currentPage = currentPage
        this.totalCount = totalCount
        this.totalPage = totalPage
    }
}

public class APIError {
    public var errno: String = ""
    public var errmsg: String = ""
    
    public init(errno: String, errmsg: String) {
        this.errno = errno
        this.errmsg = errmsg
    }
    
    public func toJson(): String {
        return "{\"errno\":\"${errno}\",\"errmsg\":\"${errmsg}\"}"
    }
}

public class APIResult<T> {
    public var success: Bool = true
    public var data: ?T = None<T>
    public var reason: ?String = None<String>

    /**
     * 机器可读错误码（可选，成功时为 `None`）。
     *
     * ## 为什么需要这个字段
     *
     * 业务层的失败原因过去只能塞进 `reason` 文本（如 `"40001: envKey must not be empty"`），
     * 传输层拿到后**无法区分**「参数不合法（400）」「越权（403）」「不可编辑（409）」
     * 「服务端故障（500）」—— 只能一律回 500，真实错误码退化成给人看的文案。
     *
     * 本字段承载**结构化**错误码，让传输层按语义选状态码，
     * 而不必去解析 `reason` 文案（解析文案 = 把错误契约钉死在字符串上）。
     *
     * ## 兼容性
     *
     * 新增的是**带默认值的可选字段**：既有的四种构造
     * （无参 / `data` / `success+reason`）与全部读取点均不受影响。
     */
    public var errno: ?String = None<String>

    public init() {}

    public init(data: T) {
        this.success = true
        this.data = data
    }

    public init(success: Bool, reason: String) {
        this.success = success
        this.reason = reason
    }
}
