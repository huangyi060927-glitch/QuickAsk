import AppKit
import Testing
@testable import QuickAskCore

@Suite struct DeepSeekRequestTests {
    private func settings(baseURL: String = "https://api.deepseek.com",
                          thinking: Bool = false,
                          systemPrompt: String = "系统提示") -> AppSettings {
        AppSettings(baseURL: baseURL,
                    model: "deepseek-flash",
                    systemPrompt: systemPrompt,
                    thinkingEnabled: thinking,
                    showFloatingBall: true)
    }

    private func body(of request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func endpointAndHeaders() throws {
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "你好")],
                settings: settings(),
                apiKey: "test-key"
            )
        )
        #expect(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
    }

    @Test func baseURLEndpointNormalization() throws {
        let withSlash = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "hi")],
                settings: settings(baseURL: "https://api.deepseek.com/"),
                apiKey: "k"
            )
        )
        #expect(withSlash.url?.absoluteString == "https://api.deepseek.com/chat/completions")

        let fullPath = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "hi")],
                settings: settings(baseURL: "https://example.com/chat/completions"),
                apiKey: "k"
            )
        )
        #expect(fullPath.url?.absoluteString == "https://example.com/chat/completions")

        #expect(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "hi")],
                settings: settings(baseURL: "   "),
                apiKey: "k"
            ) == nil
        )
    }

    @Test func textPayload() throws {
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "你好")],
                settings: settings(),
                apiKey: "k"
            )
        )
        let json = try body(of: request)
        #expect(json["model"] as? String == "deepseek-flash")
        #expect(json["stream"] as? Bool == true)
        #expect((json["stream_options"] as? [String: Any])?["include_usage"] as? Bool == true)
        #expect((json["thinking"] as? [String: Any])?["type"] as? String == "disabled")
        #expect(json["reasoning_effort"] == nil)

        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.count == 2)
        #expect(messages[0]["role"] as? String == "system")
        #expect(messages[0]["content"] as? String == "系统提示")
        #expect(messages[1]["role"] as? String == "user")
        #expect(messages[1]["content"] as? String == "你好")
    }

    @Test func thinkingEnabled() throws {
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "hi")],
                settings: settings(thinking: true),
                apiKey: "k"
            )
        )
        let json = try body(of: request)
        #expect((json["thinking"] as? [String: Any])?["type"] as? String == "enabled")
        #expect(json["reasoning_effort"] as? String == "high")
    }

    @Test func emptySystemPromptIsOmitted() throws {
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "hi")],
                settings: settings(systemPrompt: "   "),
                apiKey: "k"
            )
        )
        let messages = try #require(try body(of: request)["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["role"] as? String == "user")
    }

    @Test func imageBlocks() throws {
        let image = Attachment(image: NSImage(), data: Data([1, 2, 3, 4]), mime: "image/png")
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "看这张图", images: [image])],
                settings: settings(),
                apiKey: "k"
            )
        )
        let messages = try #require(try body(of: request)["messages"] as? [[String: Any]])
        let user = try #require(messages.last)
        let blocks = try #require(user["content"] as? [[String: Any]])
        #expect(blocks.count == 2)
        #expect(blocks[0]["type"] as? String == "text")
        #expect(blocks[0]["text"] as? String == "看这张图")
        #expect(blocks[1]["type"] as? String == "image_url")
        let imageURL = try #require(blocks[1]["image_url"] as? [String: Any])
        let expected = "data:image/png;base64,\(Data([1, 2, 3, 4]).base64EncodedString())"
        #expect(imageURL["url"] as? String == expected)
    }

    @Test func imageOnlyMessageGetsDefaultPrompt() throws {
        let image = Attachment(image: NSImage(), data: Data([9]), mime: "image/jpeg")
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "", images: [image])],
                settings: settings(),
                apiKey: "k"
            )
        )
        let messages = try #require(try body(of: request)["messages"] as? [[String: Any]])
        let user = try #require(messages.last)
        let blocks = try #require(user["content"] as? [[String: Any]])
        #expect(blocks[0]["text"] as? String == "请结合图片内容回答。")
    }

    @Test func assistantHistoryAndErrorMessages() throws {
        let messages = [
            ChatMessage(role: .user, text: "第一问"),
            ChatMessage(role: .assistant, text: "第一答", reasoning: "内部思考"),
            ChatMessage(role: .assistant, text: "失败的请求", isError: true),
            ChatMessage(role: .assistant, text: "", isStreaming: true),
            ChatMessage(role: .user, text: "第二问")
        ]
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: messages,
                settings: settings(),
                apiKey: "k"
            )
        )
        let payload = try #require(try body(of: request)["messages"] as? [[String: Any]])
        let userAndAssistant = payload.filter { ($0["role"] as? String) != "system" }
        #expect(userAndAssistant.map { $0["role"] as? String } == ["user", "assistant", "user"])
        #expect(userAndAssistant[1]["content"] as? String == "第一答")
    }

    @Test func testConnectionRequest() throws {
        let request = try #require(
            DeepSeekRequestBuilder.makeTestRequest(settings: settings(), apiKey: "k")
        )
        #expect(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        let json = try body(of: request)
        #expect(json["stream"] as? Bool == false)
        #expect(json["max_tokens"] as? Int == 8)
        #expect((json["thinking"] as? [String: Any])?["type"] as? String == "disabled")
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["role"] as? String == "user")
    }

    @Test func testConnectionRequestRejectsEmptyBaseURL() {
        #expect(
            DeepSeekRequestBuilder.makeTestRequest(
                settings: settings(baseURL: ""),
                apiKey: "k"
            ) == nil
        )
    }
}
