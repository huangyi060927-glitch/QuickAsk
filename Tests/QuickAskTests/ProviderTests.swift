import AppKit
import Testing
@testable import QuickAskCore

@Suite struct ProviderTests {
    private func body(of request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func legacySettingsBecomeDeepSeekProvider() throws {
        let data = Data(#"{"baseURL":"https://proxy.example.com","model":"deepseek-v4-pro"}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(settings.providers.count == 1)
        #expect(settings.activeProviderID == "deepseek")
        #expect(settings.activeProvider.kind == .deepseek)
        #expect(settings.baseURL == "https://proxy.example.com")
        #expect(settings.model == "deepseek-v4-pro")
        #expect(settings.activeModelSupportsImages == false)
        #expect(settings.activeModelSupportsReasoning == true)
        #expect(settings.activeProvider.keychainAccount == "deepseek-api-key")
    }

    @Test func multipleProvidersRoundTrip() throws {
        let deepSeek = ProviderProfile.deepSeek()
        let compatible = ProviderProfile(
            id: "compat",
            name: "兼容服务",
            kind: .openAICompatible,
            baseURL: "https://example.com/v1",
            model: "my-model",
            models: [
                ModelProfile(model: "my-model",
                             capabilities: ProviderCapabilities(supportsImages: true,
                                                                supportsReasoning: false))
            ],
            extraHeaders: ["X-Test": "1"],
            defaultCapabilities: ProviderCapabilities(supportsImages: false,
                                                      supportsReasoning: false)
        )
        let settings = AppSettings(providers: [deepSeek, compatible],
                                   activeProviderID: "compat")
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded == settings)
        #expect(decoded.activeProvider.name == "兼容服务")
        #expect(decoded.activeProvider.extraHeaders["X-Test"] == "1")
        #expect(decoded.activeModelSupportsImages == true)
        #expect(decoded.activeProvider.keychainAccount == "provider.compat")
        #expect(decoded.providers[0].keychainAccount == "deepseek-api-key")
    }

    @Test func capabilityEditsCreateCustomModelProfile() {
        var settings = AppSettings()
        settings.model = "my-custom-model"
        #expect(settings.activeModelSupportsImages == false)
        settings.activeModelSupportsImages = true
        #expect(settings.activeModelSupportsImages == true)
        #expect(settings.activeProvider.currentModelProfile?.model == "my-custom-model")
        #expect(settings.activeProvider.currentModelProfile?.capabilities.supportsImages == true)
    }

    @Test func addAndRemoveProvidersKeepsOne() {
        var settings = AppSettings()
        let other = ProviderProfile.openAICompatible(id: "custom",
                                                     name: "OpenAI 兼容",
                                                     baseURL: "https://example.com/v1",
                                                     model: "gpt-4o-mini")
        settings.addProvider(other)
        #expect(settings.providers.count == 2)
        #expect(settings.activeProviderID == "custom")
        let removed = settings.removeProvider("custom")
        #expect(removed?.id == "custom")
        #expect(settings.activeProviderID == "deepseek")
        #expect(settings.removeProvider("deepseek") == nil)
        #expect(settings.providers.count == 1)
    }

    @Test func duplicateProviderIDIsRegenerated() {
        var settings = AppSettings()
        var duplicate = ProviderProfile.deepSeek(name: "DeepSeek 2")
        duplicate.id = "deepseek"
        settings.addProvider(duplicate)
        #expect(settings.providers.count == 2)
        #expect(settings.providers[1].id != "deepseek")
        #expect(settings.activeProviderID == settings.providers[1].id)
    }

    @Test func openAICompatibleRequestUsesProviderConfig() throws {
        let provider = ProviderProfile(
            id: "compat",
            name: "兼容",
            kind: .openAICompatible,
            baseURL: "https://example.com/v1/",
            model: "my-model",
            extraHeaders: ["X-Custom": "yes"]
        )
        let settings = AppSettings(providers: [provider], activeProviderID: "compat")
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "你好")],
                settings: settings,
                apiKey: "key"
            )
        )
        #expect(request.url?.absoluteString == "https://example.com/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "X-Custom") == "yes")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer key")
        let json = try body(of: request)
        #expect(json["model"] as? String == "my-model")
        #expect(json["thinking"] == nil)
        #expect(json["reasoning_effort"] == nil)
    }

    @Test func openAICompatibleReasoningFlagSendsReasoningEffort() throws {
        let model = ModelProfile(
            model: "reasoner",
            capabilities: ProviderCapabilities(supportsImages: false, supportsReasoning: true)
        )
        let provider = ProviderProfile(
            id: "compat",
            name: "兼容",
            kind: .openAICompatible,
            baseURL: "https://example.com/v1",
            model: "reasoner",
            models: [model]
        )
        var settings = AppSettings(providers: [provider], activeProviderID: "compat")
        settings.thinkingEnabled = true
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "hi")],
                settings: settings,
                apiKey: "key"
            )
        )
        let json = try body(of: request)
        #expect(json["reasoning_effort"] as? String == "high")
        #expect(json["thinking"] == nil)
    }

    @Test func customAuthorizationHeaderOverridesBearer() throws {
        let provider = ProviderProfile(
            id: "compat",
            name: "兼容",
            kind: .openAICompatible,
            baseURL: "https://example.com/v1",
            model: "m",
            extraHeaders: ["Authorization": "Token custom"]
        )
        let settings = AppSettings(providers: [provider], activeProviderID: "compat")
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "hi")],
                settings: settings,
                apiKey: "key"
            )
        )
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Token custom")
    }

    @Test func textOnlyProviderOmitsHistoricalImages() throws {
        let provider = ProviderProfile.openAICompatible(id: "text",
                                                        name: "文本",
                                                        baseURL: "https://example.com/v1",
                                                        model: "text-only")
        let settings = AppSettings(providers: [provider], activeProviderID: "text")
        let attachment = QuickAskCore.Attachment(image: NSImage(), data: Data([1]), mime: "image/png")
        let request = try #require(
            DeepSeekRequestBuilder.makeRequest(
                messages: [ChatMessage(role: .user, text: "看这个", images: [attachment])],
                settings: settings,
                apiKey: "key"
            )
        )
        let json = try body(of: request)
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.last?["content"] as? String == "看这个")
        #expect(messages.last?["content"] as? [[String: Any]] == nil)
    }

    @Test func emptyModelReturnsNoRequest() {
        var settings = AppSettings()
        settings.model = ""
        #expect(DeepSeekRequestBuilder.makeRequest(
            messages: [ChatMessage(role: .user, text: "hi")],
            settings: settings,
            apiKey: "key"
        ) == nil)
        #expect(DeepSeekRequestBuilder.makeTestRequest(settings: settings, apiKey: "key") == nil)
    }
}
