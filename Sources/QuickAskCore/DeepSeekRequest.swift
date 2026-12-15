import Foundation

/// 把会话消息转换成 OpenAI 兼容的 Chat Completions 请求。
/// DeepSeek 的 thinking / reasoning_effort 字段按 Provider 类型和能力标志添加。
enum DeepSeekRequestBuilder {
    private static func endpointURL(provider: ProviderProfile) -> URL? {
        var base = provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        return URL(string: endpoint)
    }

    static func makeRequest(messages: [ChatMessage],
                            settings: AppSettings,
                            apiKey: String) -> URLRequest? {
        let provider = settings.activeProvider
        guard let url = endpointURL(provider: provider) else { return nil }
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { return nil }

        var payloadMessages: [[String: Any]] = []
        let systemPrompt = settings.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !systemPrompt.isEmpty {
            payloadMessages.append(["role": "system", "content": systemPrompt])
        }

        for message in messages where !message.isError {
            switch message.role {
            case .user:
                if message.images.isEmpty || !provider.currentCapabilities.supportsImages {
                    let text: String
                    if message.text.isEmpty && !message.images.isEmpty {
                        text = "[图片已省略：当前模型不支持图片输入]"
                    } else {
                        text = message.text
                    }
                    payloadMessages.append(["role": "user", "content": text])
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
            "model": model,
            "messages": payloadMessages,
            "stream": true,
            "stream_options": ["include_usage": true]
        ]
        switch provider.kind {
        case .deepseek:
            if settings.thinkingEnabled, provider.currentCapabilities.supportsReasoning {
                payload["thinking"] = ["type": "enabled"]
                payload["reasoning_effort"] = "high"
            } else {
                payload["thinking"] = ["type": "disabled"]
            }
        case .openAICompatible:
            if settings.thinkingEnabled, provider.currentCapabilities.supportsReasoning {
                payload["reasoning_effort"] = "high"
            }
        }

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        applyHeaders(provider.extraHeaders, to: &request)
        applyAuthorization(apiKey: apiKey, provider: provider, to: &request)
        request.httpBody = body
        return request
    }

    /// 设置页“测试连接”用的极小请求：不流式、关闭思考、最多 8 个 token。
    static func makeTestRequest(settings: AppSettings, apiKey: String) -> URLRequest? {
        let provider = settings.activeProvider
        guard let url = endpointURL(provider: provider) else { return nil }
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { return nil }
        var payload: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "ping"]],
            "stream": false,
            "max_tokens": 8
        ]
        if provider.kind == .deepseek {
            payload["thinking"] = ["type": "disabled"]
        }
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyHeaders(provider.extraHeaders, to: &request)
        applyAuthorization(apiKey: apiKey, provider: provider, to: &request)
        request.httpBody = body
        return request
    }

    private static func applyHeaders(_ extraHeaders: [String: String], to request: inout URLRequest) {
        for (name, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
    }

    private static func applyAuthorization(apiKey: String,
                                           provider: ProviderProfile,
                                           to request: inout URLRequest) {
        let hasCustomAuthorization = provider.extraHeaders.keys.contains {
            $0.caseInsensitiveCompare("Authorization") == .orderedSame
        }
        guard !hasCustomAuthorization else { return }
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    }
}
