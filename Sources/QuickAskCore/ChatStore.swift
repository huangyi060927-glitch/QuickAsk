import AppKit
import Combine
import Foundation

@MainActor
public final class ChatStore: ObservableObject {
    @Published public var messages: [ChatMessage] = []
    @Published public var input: String = ""
    @Published public var attachments: [Attachment] = []
    @Published public var isStreaming = false
    @Published public var notice: String?
    @Published public private(set) var hasKey = false
    @Published public var revision = 0

    @Published public var settings: AppSettings {
        didSet { persistSettings() }
    }

    private let defaults = UserDefaults.standard
    private var streamTask: Task<Void, Never>?
    private var generation = 0

    private static let settingsKey = "QuickAsk.settings.v1"

    public init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        hasKey = !apiKey().isEmpty
    }

    // MARK: - Key

    public func apiKey() -> String {
        if let key = APIKeyStore.read(), !key.isEmpty { return key }
        if let env = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"], !env.isEmpty {
            return env
        }
        return ""
    }

    @discardableResult
    public func saveAPIKey(_ key: String) -> Bool {
        let saved = APIKeyStore.save(key)
        hasKey = !apiKey().isEmpty
        return saved
    }

    // MARK: - Composer

    public var canSend: Bool {
        hasKey && !isStreaming
            && (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    public func addAttachment(_ data: Data) {
        guard let attachment = Attachment(data: data) else {
            notice = "无法读取图片，请重新截图。"
            return
        }
        let total = attachments.reduce(0) { $0 + $1.data.count } + attachment.data.count
        guard total <= 6_000_000 else {
            notice = "图片总量超过 6 MB，请删除一张或缩小截图范围。"
            return
        }
        attachments.append(attachment)
        notice = nil
        revision += 1
    }

    public func removeAttachment(_ id: UUID) {
        attachments.removeAll { $0.id == id }
        notice = nil
        revision += 1
    }

    // MARK: - Conversations

    public func send() {
        guard !isStreaming else { return }
        guard hasKey else {
            notice = "请先在设置中填入 DeepSeek API Key。"
            return
        }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        let total = attachments.reduce(0) { $0 + $1.data.count }
        guard total <= 6_000_000 else {
            notice = "图片总量超过 6 MB，请删除一张或缩小截图范围。"
            return
        }

        notice = nil
        let userMessage = ChatMessage(role: .user, text: text, images: attachments)
        messages.append(userMessage)
        input = ""
        attachments.removeAll()
        startCompletion(history: messages)
    }

    /// 重新请求最后一个用户问题的回答；用于失败后的“重试”和“重新生成”。
    public func regenerateLast() {
        guard !isStreaming else { return }
        guard hasKey else {
            notice = "请先在设置中填入 DeepSeek API Key。"
            return
        }
        guard let userIndex = messages.lastIndex(where: { $0.role == .user }) else { return }
        if userIndex + 1 < messages.count {
            messages.removeSubrange((userIndex + 1)..<messages.count)
        }
        notice = nil
        startCompletion(history: messages)
    }

    private func startCompletion(history: [ChatMessage]) {
        let placeholder = ChatMessage(role: .assistant, text: "", isStreaming: true)
        messages.append(placeholder)
        isStreaming = true
        revision += 1

        generation += 1
        let currentGeneration = generation
        streamTask = Task { [weak self] in
            guard let self else { return }
            guard let request = DeepSeekRequestBuilder.makeRequest(
                messages: history,
                settings: self.settings,
                apiKey: self.apiKey()
            ) else {
                self.fail(placeholderID: placeholder.id,
                          message: "API 地址无效，请检查设置中的 Base URL。",
                          generation: currentGeneration)
                return
            }
            await self.consume(request: request,
                               placeholderID: placeholder.id,
                               generation: currentGeneration)
        }
    }

    public func stop() {
        streamTask?.cancel()
    }

    public func newChat() {
        generation += 1
        streamTask?.cancel()
        streamTask = nil
        messages.removeAll()
        input = ""
        attachments.removeAll()
        notice = nil
        isStreaming = false
        revision += 1
    }

    // MARK: - Connection test

    public func testConnection() async -> DeepSeekTestResult {
        await DeepSeekClient.testConnection(settings: settings, apiKey: apiKey())
    }

    // MARK: - DeepSeek request

    private func consume(request: URLRequest, placeholderID: UUID, generation: Int) async {
        var pendingContent = ""
        var pendingReasoning = ""
        var lastFlush = Date()

        func flush() {
            guard !pendingContent.isEmpty || !pendingReasoning.isEmpty else { return }
            let content = pendingContent
            let reasoning = pendingReasoning
            pendingContent = ""
            pendingReasoning = ""
            lastFlush = Date()
            guard let index = messages.firstIndex(where: { $0.id == placeholderID }) else { return }
            if !reasoning.isEmpty { messages[index].reasoning += reasoning }
            if !content.isEmpty { messages[index].text += content }
            revision += 1
        }

        do {
            for try await event in DeepSeekClient.stream(request: request) {
                if let reasoning = event.reasoning, !reasoning.isEmpty {
                    pendingReasoning += reasoning
                }
                if let content = event.content, !content.isEmpty {
                    pendingContent += content
                }
                if Date().timeIntervalSince(lastFlush) >= 0.05 {
                    flush()
                }
            }
            flush()
            if let index = messages.firstIndex(where: { $0.id == placeholderID }) {
                if messages[index].text.isEmpty {
                    messages[index].text = Task.isCancelled ? "（已停止）" : "（模型没有返回内容）"
                }
                messages[index].isStreaming = false
            }
        } catch {
            flush()
            if let index = messages.firstIndex(where: { $0.id == placeholderID }) {
                if Task.isCancelled {
                    if messages[index].text.isEmpty { messages[index].text = "（已停止）" }
                } else {
                    if messages[index].text.isEmpty {
                        messages[index].text = "请求失败：\(error.localizedDescription)"
                    } else {
                        messages[index].text += "\n\n请求失败：\(error.localizedDescription)"
                    }
                    messages[index].isError = true
                }
                messages[index].isStreaming = false
            }
        }

        if generation == self.generation {
            isStreaming = false
            streamTask = nil
            revision += 1
        }
    }

    private func fail(placeholderID: UUID, message: String, generation: Int) {
        if let index = messages.firstIndex(where: { $0.id == placeholderID }) {
            messages[index].text = "请求失败：\(message)"
            messages[index].isError = true
            messages[index].isStreaming = false
        }
        if generation == self.generation {
            isStreaming = false
            streamTask = nil
            revision += 1
        }
    }

    // MARK: - Settings persistence

    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.settingsKey)
        }
    }
}
