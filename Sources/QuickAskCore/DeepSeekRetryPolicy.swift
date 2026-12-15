import Foundation

/// DeepSeek 请求的重试分类和退避策略。
/// 这里只做纯计算，方便单元测试；实际重试循环在 DeepSeekClient 中。
enum DeepSeekRetryPolicy {
    static let maxAutomaticRetries = 2
    static let maxAutoRetryDelay: TimeInterval = 15
    static let baseDelay: TimeInterval = 1

    static func isRetryable(_ error: Error) -> Bool {
        if let error = error as? DeepSeekError {
            switch error {
            case .http(let status, _, _):
                return status == 408 || status == 425 || status == 429 || (500...599).contains(status)
            case .stream(_, let retryable, _):
                return retryable
            }
        }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
                 .dnsLookupFailed, .notConnectedToInternet, .resourceUnavailable:
                return true
            default:
                return false
            }
        }
        return false
    }

    static func retryAfter(_ error: Error) -> TimeInterval? {
        if let error = error as? DeepSeekError {
            switch error {
            case .http(_, _, let retryAfter): return retryAfter
            case .stream(_, _, let retryAfter): return retryAfter
            }
        }
        return nil
    }

    /// 返回 nil 表示不应自动重试。
    static func delay(for error: Error, attempt: Int) -> TimeInterval? {
        guard isRetryable(error) else { return nil }
        if let retryAfter = retryAfter(error) {
            // 服务端要求等待太久时不要悄悄卡住界面，交给用户点“重试”。
            guard retryAfter <= maxAutoRetryDelay else { return nil }
            return max(retryAfter, 0.1)
        }
        let delay = baseDelay * pow(2, Double(attempt))
        return min(delay, maxAutoRetryDelay)
    }

    static func isRetryableStreamError(code: String?, message: String) -> Bool {
        let text = ((code ?? "") + " " + message).lowercased()
        let keywords = [
            "overload", "capacity", "rate limit", "rate_limit", "too many requests",
            "timeout", "timed out", "unavailable", "try again", "busy", "server_error"
        ]
        return keywords.contains { text.contains($0) }
    }

    static func parseRetryAfter(_ value: String?) -> TimeInterval? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        // 支持秒数；HTTP-date 形式暂不解析。
        return Double(value)
    }

    static func parseRetryAfterMilliseconds(_ value: String?) -> TimeInterval? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty,
              let milliseconds = Double(value) else { return nil }
        return milliseconds / 1000
    }

    /// 从 DeepSeek 流式错误对象的 headers 里解析 Retry-After。
    static func retryAfter(fromErrorObject error: Any?) -> TimeInterval? {
        guard let dictionary = error as? [String: Any],
              let headers = dictionary["headers"] as? [String: Any] else { return nil }
        if let value = headers["retry-after"] as? String,
           let seconds = parseRetryAfter(value) {
            return seconds
        }
        if let value = headers["retry-after-ms"] as? String,
           let seconds = parseRetryAfterMilliseconds(value) {
            return seconds
        }
        return nil
    }
}
