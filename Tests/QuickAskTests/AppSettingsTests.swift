import AppKit
import Testing
@testable import QuickAskCore

@Suite struct AppSettingsTests {
    @Test func partialJSONUsesDefaults() throws {
        let data = Data(#"{"model":"deepseek-v4-pro"}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(settings.model == "deepseek-v4-pro")
        #expect(settings.baseURL == "https://api.deepseek.com")
        #expect(settings.systemPrompt == AppSettings.defaultSystemPrompt)
        #expect(settings.thinkingEnabled == false)
        #expect(settings.showFloatingBall == true)
        #expect(settings.saveHistory == true)
        #expect(settings.saveScreenshots == true)
        #expect(settings.historyStorageLimitMB == 200)
        #expect(settings.contextBudgetTokens == 64_000)
        #expect(settings.hotKey == .defaultToggle)
        #expect(settings.captureHotKey == .defaultCapture)
        #expect(settings.appearance == .system)
        #expect(settings.sendOnReturn == false)
    }

    @Test func roundTrip() throws {
        let original = AppSettings(baseURL: "https://example.com",
                                   model: "custom-model",
                                   systemPrompt: "prompt",
                                   thinkingEnabled: true,
                                   showFloatingBall: false)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded == original)
    }

    @Test func historyFlagsRoundTrip() throws {
        var settings = AppSettings()
        settings.saveHistory = false
        settings.saveScreenshots = false
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded == settings)
        #expect(decoded.saveHistory == false)
        #expect(decoded.saveScreenshots == false)
    }

    @Test func sendOnReturnRoundTrip() throws {
        var settings = AppSettings()
        settings.sendOnReturn = true
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded.sendOnReturn == true)
        #expect(decoded == settings)
    }

    @Test func historyStorageLimitRoundTrip() throws {
        var settings = AppSettings()
        settings.historyStorageLimitMB = 500
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded.historyStorageLimitMB == 500)
        #expect(decoded == settings)
    }
}
