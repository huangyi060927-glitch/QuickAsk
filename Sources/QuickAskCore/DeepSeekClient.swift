import Foundation

struct DeepSeekStreamEvent: Sendable {
    var content: String?
    var reasoning: String?
    var usage: TokenUsage?
}

enum DeepSeekError: LocalizedError {
    case http(Int, String, retryAfter: TimeInterval?)
    case stream(message: String, retryable: Bool, retryAfter: TimeInterval?)

    var errorDescription: String? {
        switch self {
        case .http(let code, let message, _):
            return "HTTP \(code)：\(message)"
        case .stream(let message, _, _):
            return message
        }
    }
}

public struct DeepSeekTestResult: Sendable {
    public let success: Bool
    public let message: String
    public let latencyMilliseconds: Int?

    public init(success: Bool, message: String, latencyMilliseconds: Int?) {
        self.success = success
        self.message = message
        self.latencyMilliseconds = latencyMilliseconds
    }
}

enum DeepSeekClient {
    /// 以 SSE 形式流式读取 DeepSeek Chat Completions。
    /// 在尚未收到任何内容时，对 429 / 5xx / 网络抖动做有限次退避重试。
    static func stream(request: URLRequest) -> AsyncThrowingStream<DeepSeekStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var attempt = 0
                while true {
                    var delivered = false
                    do {
                        try await Self.streamOnce(request: request,
                                                  continuation: continuation,
                                                  delivered: &delivered)
                        continuation.finish()
                        return
                    } catch {
                        if Task.isCancelled {
                            continuation.finish(throwing: CancellationError())
                            return
                        }
                        guard !delivered,
                              attempt < DeepSeekRetryPolicy.maxAutomaticRetries,
                              let delay = DeepSeekRetryPolicy.delay(for: error, attempt: attempt)
                        else {
                            continuation.finish(throwing: error)
                            return
                        }
                        attempt += 1
                        if delay > 0 {
                            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        }
                        if Task.isCancelled {
                            continuation.finish(throwing: CancellationError())
                            return
                        }
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func streamOnce(
        request: URLRequest,
        continuation: AsyncThrowingStream<DeepSeekStreamEvent, Error>.Continuation,
        delivered: inout Bool
    ) async throws {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DeepSeekError.http(0, "没有收到 HTTP 响应", retryAfter: nil)
        }
        guard http.statusCode == 200 else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            let message = Self.extractErrorMessage(from: body)
                ?? String(data: body, encoding: .utf8)
                ?? ""
            let retryAfter = DeepSeekRetryPolicy.parseRetryAfter(
                http.value(forHTTPHeaderField: "Retry-After")
            )
            throw DeepSeekError.http(http.statusCode,
                                     message.isEmpty ? "请求失败" : message,
                                     retryAfter: retryAfter)
        }

        for try await line in bytes.lines {
            if Task.isCancelled { break }
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if payload == "[DONE]" { break }
            if let event = try Self.parsePayload(payload) {
                delivered = true
                continuation.yield(event)
            }
        }
    }

    static func parsePayload(_ payload: String) throws -> DeepSeekStreamEvent? {
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        if let error = object["error"] {
            let errorDictionary = error as? [String: Any]
            let message = errorDictionary?["message"] as? String
                ?? (error as? String)
                ?? "服务返回错误"
            let code = (errorDictionary?["code"] as? String)
                ?? (errorDictionary?["type"] as? String)
            let retryable = DeepSeekRetryPolicy.isRetryableStreamError(code: code, message: message)
            let retryAfter = DeepSeekRetryPolicy.retryAfter(fromErrorObject: error)
            throw DeepSeekError.stream(message: message,
                                       retryable: retryable,
                                       retryAfter: retryAfter)
        }

        var content: String?
        var reasoning: String?
        if let choices = object["choices"] as? [[String: Any]],
           let delta = choices.first?["delta"] as? [String: Any] {
            content = delta["content"] as? String
            reasoning = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String)
        }

        var usage: TokenUsage?
        if let usageDictionary = object["usage"] as? [String: Any],
           let promptTokens = usageDictionary["prompt_tokens"] as? Int,
           let completionTokens = usageDictionary["completion_tokens"] as? Int {
            let total = usageDictionary["total_tokens"] as? Int
                ?? promptTokens + completionTokens
            usage = TokenUsage(promptTokens: promptTokens,
                               completionTokens: completionTokens,
                               totalTokens: total,
                               estimated: false)
        }

        guard content != nil || reasoning != nil || usage != nil else { return nil }
        return DeepSeekStreamEvent(content: content, reasoning: reasoning, usage: usage)
    }

    static func extractErrorMessage(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let error = object["error"] as? [String: Any],
           let message = error["message"] as? String, !message.isEmpty {
            return message
        }
        if let message = object["message"] as? String, !message.isEmpty {
            return message
        }
        return nil
    }

    /// 设置页的“测试连接”：发送一个极小的非流式请求，验证 Key / Base URL / 模型。
    static func testConnection(settings: AppSettings, apiKey: String) async -> DeepSeekTestResult {
        guard !apiKey.isEmpty else {
            return DeepSeekTestResult(success: false,
                                      message: "请先填入 API Key",
                                      latencyMilliseconds: nil)
        }
        guard let request = DeepSeekRequestBuilder.makeTestRequest(settings: settings, apiKey: apiKey) else {
            return DeepSeekTestResult(success: false,
                                      message: "Base URL 或模型无效，请检查设置",
                                      latencyMilliseconds: nil)
        }

        let started = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let latency = Int(Date().timeIntervalSince(started) * 1000)
            guard let http = response as? HTTPURLResponse else {
                return DeepSeekTestResult(success: false,
                                          message: "没有收到 HTTP 响应",
                                          latencyMilliseconds: latency)
            }
            if (200..<300).contains(http.statusCode) {
                return DeepSeekTestResult(success: true,
                                          message: "连接成功（\(latency) ms）",
                                          latencyMilliseconds: latency)
            }
            let message = Self.extractErrorMessage(from: data)
                ?? String(data: data, encoding: .utf8)
                ?? ""
            let detail = message.isEmpty ? "" : "：\(message)"
            return DeepSeekTestResult(success: false,
                                      message: "连接失败：HTTP \(http.statusCode)\(detail)",
                                      latencyMilliseconds: latency)
        } catch {
            return DeepSeekTestResult(success: false,
                                      message: "连接失败：\(error.localizedDescription)",
                                      latencyMilliseconds: nil)
        }
    }
}
