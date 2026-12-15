import Foundation

/// 把会话消息转换成 DeepSeek 的 OpenAI 兼容请求。
/// 独立出来方便单元测试，不依赖 UI 或网络。
enum DeepSeekRequestBuilder {
    private static func endpointURL(settings: AppSettings) -> URL? {
        var base = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        return URL(string: endpoint)
    }

    static func makeRequest(messages: [ChatMessage],
                            settings: AppSettings,
                            apiKey: String) -> URLRequest? {
        guard let url = endpointURL(settings: settings) else { return nil }

        var payloadMessages: [[String: Any]] = []
        let systemPrompt = settings.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !systemPrompt.isEmpty {
            payloadMessages.append(["role": "system", "content": systemPrompt])
        }

        for message in messages where !message.isError {
            switch message.role {
            case .user:
                if message.images.isEmpty {
                    payloadMessages.append(["role": "user", "content": message.text])
                } else {
                    var blocks: [[String: Any]] = []
                    let text = message.text.isEmpty ? "请结合图片内容回答。" : message.text
                    blocks.append(["type": "text", "text": text])
                    for image in message.images {
                        let dataURL = "data:\(image.mime);base64,\(image.data.base64EncodedString())"
                        blocks.append([
                            "type": "image_url",
                            "image_url": ["url": dataURL]
                        ])
                    }
                    payloadMessages.append(["role": "user", "content": blocks])
                }
            case .assistant:
                if !message.text.isEmpty {
                    payloadMessages.append(["role": "assistant", "content": message.text])
                }
            }
        }

        var payload: [String: Any] = [
            "model": settings.model,
            "messages": payloadMessages,
            "stream": true,
            "stream_options": ["include_usage": true]
        ]
        if settings.thinkingEnabled {
            payload["thinking"] = ["type": "enabled"]
            payload["reasoning_effort"] = "high"
        } else {
            payload["thinking"] = ["type": "disabled"]
        }

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        return request
    }

    /// 设置页“测试连接”用的极小请求：不流式、关闭思考、最多 8 个 token。
    static func makeTestRequest(settings: AppSettings, apiKey: String) -> URLRequest? {
        guard let url = endpointURL(settings: settings) else { return nil }
        let payload: [String: Any] = [
            "model": settings.model,
            "messages": [["role": "user", "content": "ping"]],
            "stream": false,
            "max_tokens": 8,
            "thinking": ["type": "disabled"]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        return request
    }
}
