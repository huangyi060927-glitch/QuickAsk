import Foundation

/// 把会话消息转换成 DeepSeek 的 OpenAI 兼容请求。
/// 独立出来方便单元测试，不依赖 UI 或网络。
enum DeepSeekRequestBuilder {
    static func makeRequest(messages: [ChatMessage],
                            settings: AppSettings,
                            apiKey: String) -> URLRequest? {
        var base = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        guard let url = URL(string: endpoint) else { return nil }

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
            "stream": true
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
}
