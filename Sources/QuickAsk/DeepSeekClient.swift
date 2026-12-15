import Foundation

struct DeepSeekStreamEvent: Sendable {
    var content: String?
    var reasoning: String?
}

enum DeepSeekError: LocalizedError {
    case http(Int, String)
    case stream(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let message):
            return "HTTP \(code)：\(message)"
        case .stream(let message):
            return message
        }
    }
}

enum DeepSeekClient {
    /// 以 SSE 形式流式读取 DeepSeek Chat Completions。
    static func stream(request: URLRequest) -> AsyncThrowingStream<DeepSeekStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw DeepSeekError.http(0, "没有收到 HTTP 响应")
                    }
                    guard http.statusCode == 200 else {
                        var body = Data()
                        for try await byte in bytes { body.append(byte) }
                        let message = Self.extractErrorMessage(from: body)
                            ?? String(data: body, encoding: .utf8)
                            ?? ""
                        throw DeepSeekError.http(http.statusCode,
                                                  message.isEmpty ? "请求失败" : message)
                    }

                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if payload == "[DONE]" { break }
                        if let event = try Self.parsePayload(payload) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func parsePayload(_ payload: String) throws -> DeepSeekStreamEvent? {
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        if let error = object["error"] {
            let message = (error as? [String: Any])?["message"] as? String
                ?? (error as? String)
                ?? "服务返回错误"
            throw DeepSeekError.stream(message)
        }

        guard let choices = object["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any]
        else { return nil }

        let content = delta["content"] as? String
        let reasoning = delta["reasoning_content"] as? String
        guard content != nil || reasoning != nil else { return nil }
        return DeepSeekStreamEvent(content: content, reasoning: reasoning)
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
}
