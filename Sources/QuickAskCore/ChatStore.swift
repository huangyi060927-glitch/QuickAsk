import AppKit
import Combine
import Foundation

@MainActor
public final class ChatStore: ObservableObject {
    @Published public private(set) var conversations: [Conversation]
    @Published public private(set) var activeConversationID: UUID
    @Published public var input: String = ""
    @Published public var attachments: [Attachment] = []
    @Published public var isStreaming = false
    @Published public var notice: String? {
        didSet {
            if notice != oldValue {
                noticeKind = .info
            }
        }
    }
    @Published public var noticeKind: NoticeKind = .info
    @Published public var shortcutError: String?
    @Published public private(set) var hasKey = false
    @Published public var revision = 0
    @Published public var contextOmittedCount = 0

    @Published public var settings: AppSettings {
        didSet { settingsDidChange(from: oldValue) }
    }

    private let defaults = UserDefaults.standard
    private let persistence: ConversationPersistence
    private var streamTask: Task<Void, Never>?
    private var generation = 0
    private var streamingConversationID: UUID?
    private var streamingMessageID: UUID?

    private static let settingsKey = "QuickAsk.settings.v1"

    public init(persistence: ConversationPersistence = .shared) {
        self.persistence = persistence

        let loadedSettings: AppSettings
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            loadedSettings = decoded
        } else {
            loadedSettings = AppSettings()
        }
        self.settings = loadedSettings

        let loaded = loadedSettings.saveHistory ? persistence.load() : []
        let cleaned = Self.cleanedConversations(loaded)
        self.conversations = cleaned
        self.activeConversationID = cleaned[0].id
        self.hasKey = !self.apiKey().isEmpty
    }

    // MARK: - Active conversation

    public var activeConversation: Conversation? {
        conversations.first { $0.id == activeConversationID }
    }

    public var messages: [ChatMessage] {
        activeConversation?.messages ?? []
    }

    public var sortedConversations: [Conversation] {
        conversations.sorted { lhs, rhs in
            if lhs.updatedAt == rhs.updatedAt {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    /// 当前会话完整历史（含 system prompt）的本地 token 估算。
    public var contextEstimateTokens: Int {
        TokenEstimator.estimate(messages: messages, systemPrompt: settings.systemPrompt)
    }

    /// 当前会话所有已返回 answer 的累计 token。
    public var conversationTokenUsage: Int {
        messages.compactMap { $0.usage?.totalTokens }.reduce(0, +)
    }

    private static func cleanedConversations(_ input: [Conversation]) -> [Conversation] {
        let sorted = input.sorted { $0.updatedAt > $1.updatedAt }
        var result: [Conversation] = []
        var keptEmpty = false
        for conversation in sorted {
            if conversation.messages.isEmpty {
                guard !keptEmpty else { continue }
                keptEmpty = true
            }
            result.append(conversation)
        }
        if result.isEmpty {
            result = [Conversation()]
        }
        return result
    }

    private func updateConversation(id: UUID, _ body: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        body(&conversations[index])
        revision += 1
    }

    // MARK: - Key

    public func apiKey() -> String {
        apiKey(for: settings.activeProvider)
    }

    public func apiKey(for provider: ProviderProfile) -> String {
        if let key = APIKeyStore.read(account: provider.keychainAccount), !key.isEmpty {
            return key
        }
        if provider.kind == .deepseek,
           let env = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"], !env.isEmpty {
            return env
        }
        return ""
    }

    @discardableResult
    public func saveAPIKey(_ key: String) -> Bool {
        let saved = APIKeyStore.save(key, account: settings.activeProvider.keychainAccount)
        hasKey = !apiKey().isEmpty
        return saved
    }

    public func addProvider(_ provider: ProviderProfile) {
        settings.addProvider(provider)
        hasKey = !apiKey().isEmpty
    }

    @discardableResult
    public func removeProvider(_ id: String) -> Bool {
        guard let removed = settings.removeProvider(id) else { return false }
        _ = APIKeyStore.save("", account: removed.keychainAccount)
        hasKey = !apiKey().isEmpty
        return true
    }

    public func setActiveProvider(_ id: String) {
        settings.setActiveProvider(id)
        hasKey = !apiKey().isEmpty
    }

    public func ensureCurrentModel() {
        settings.ensureCurrentModel()
    }

    // MARK: - Composer

    public var canSend: Bool {
        hasKey && !isStreaming
            && !settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
            && (attachments.isEmpty || settings.activeModelSupportsImages)
    }

    public func addAttachment(_ data: Data) {
        guard settings.activeModelSupportsImages else {
            notice = "当前模型不支持图片输入，请先切换支持图片的模型，或在设置里调整模型能力。"
            return
        }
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

    /// 从剪贴板或拖放接收图片。文件 URL 会读取文件内容，其它条目按图片数据类型读取。
    public func addImages(from providers: [NSItemProvider]) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier("public.file-url") {
                provider.loadDataRepresentation(forTypeIdentifier: "public.file-url") { [weak self] data, _ in
                    guard let data,
                          let url = URL(dataRepresentation: data, relativeTo: nil),
                          let fileData = try? Data(contentsOf: url) else { return }
                    DispatchQueue.main.async {
                        self?.addAttachment(fileData)
                    }
                }
                continue
            }
            let types = ["public.png", "public.tiff", "public.jpeg", "public.image"]
            guard let type = types.first(where: { provider.hasItemConformingToTypeIdentifier($0) }) else {
                continue
            }
            provider.loadDataRepresentation(forTypeIdentifier: type) { [weak self] data, _ in
                guard let data else { return }
                DispatchQueue.main.async {
                    self?.addAttachment(data)
                }
            }
        }
    }

    // MARK: - Sending

    public func send() {
        guard !isStreaming else { return }
        guard hasKey else {
            notice = "请先在设置中填入 API Key。"
            return
        }
        guard !settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            notice = "请先在设置中填写模型名。"
            return
        }
        guard !settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            notice = "请先在设置中填写 API 地址（Base URL）。"
            return
        }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        guard attachments.isEmpty || settings.activeModelSupportsImages else {
            notice = "当前模型不支持图片输入，请移除截图或切换支持图片的模型。"
            return
        }
        let total = attachments.reduce(0) { $0 + $1.data.count }
        guard total <= 6_000_000 else {
            notice = "图片总量超过 6 MB，请删除一张或缩小截图范围。"
            return
        }
        guard let index = conversations.firstIndex(where: { $0.id == activeConversationID }) else { return }

        notice = nil
        let userMessage = ChatMessage(role: .user, text: text, images: attachments)
        conversations[index].messages.append(userMessage)
        conversations[index].updatedAt = Date()
        if conversations[index].title == Conversation.defaultTitle || conversations[index].title.isEmpty {
            conversations[index].title = Conversation.makeTitle(from: text)
        }
        let history = conversations[index].messages
        let conversationID = conversations[index].id
        input = ""
        attachments.removeAll()
        revision += 1
        persistNow()
        startCompletion(conversationID: conversationID, history: history)
    }

    /// 重新请求最后一个用户问题的回答；用于失败后的“重试”和“重新生成”。
    public func regenerateLast() {
        guard !isStreaming else { return }
        guard hasKey else {
            notice = "请先在设置中填入 API Key。"
            return
        }
        guard !settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            notice = "请先在设置中填写模型名。"
            return
        }
        guard !settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            notice = "请先在设置中填写 API 地址（Base URL）。"
            return
        }
        guard let index = conversations.firstIndex(where: { $0.id == activeConversationID }) else { return }
        guard let userIndex = conversations[index].messages.lastIndex(where: { $0.role == .user }) else { return }
        if userIndex + 1 < conversations[index].messages.count {
            conversations[index].messages.removeSubrange((userIndex + 1)..<conversations[index].messages.count)
        }
        conversations[index].updatedAt = Date()
        let history = conversations[index].messages
        let conversationID = conversations[index].id
        notice = nil
        revision += 1
        persistNow()
        startCompletion(conversationID: conversationID, history: history)
    }

    private func startCompletion(conversationID: UUID, history: [ChatMessage]) {
        guard let index = conversations.firstIndex(where: { $0.id == conversationID }) else { return }
        let placeholder = ChatMessage(role: .assistant, text: "", isStreaming: true)
        conversations[index].messages.append(placeholder)
        conversations[index].updatedAt = Date()
        streamingConversationID = conversationID
        streamingMessageID = placeholder.id
        isStreaming = true
        revision += 1

        generation += 1
        let currentGeneration = generation
        let settings = self.settings
        let apiKey = self.apiKey()
        let prepared = ContextBuilder.prepare(messages: history,
                                              systemPrompt: settings.systemPrompt,
                                              budgetTokens: settings.contextBudgetTokens)
        contextOmittedCount = prepared.omittedMessageCount

        streamTask = Task { [weak self] in
            guard let self else { return }
            guard let request = DeepSeekRequestBuilder.makeRequest(
                messages: prepared.messages,
                settings: settings,
                apiKey: apiKey
            ) else {
                await self.fail(placeholderID: placeholder.id,
                                conversationID: conversationID,
                                message: "API 地址或模型无效，请检查设置。",
                                generation: currentGeneration)
                return
            }
            await self.consume(request: request,
                               placeholderID: placeholder.id,
                               conversationID: conversationID,
                               promptEstimate: prepared.estimatedTokens,
                               generation: currentGeneration)
        }
    }

    public func stop() {
        streamTask?.cancel()
    }

    /// 立即中断当前生成并收尾，用于切换/新建/删除对话和清空历史。
    private func abortStreaming() {
        guard isStreaming || streamTask != nil else { return }
        generation += 1
        streamTask?.cancel()
        streamTask = nil
        if let conversationID = streamingConversationID,
           let messageID = streamingMessageID,
           let conversationIndex = conversations.firstIndex(where: { $0.id == conversationID }),
           let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == messageID }) {
            conversations[conversationIndex].messages[messageIndex].isStreaming = false
            if conversations[conversationIndex].messages[messageIndex].text.isEmpty {
                conversations[conversationIndex].messages[messageIndex].text = "（已停止）"
            }
        }
        isStreaming = false
        streamingConversationID = nil
        streamingMessageID = nil
        revision += 1
    }

    // MARK: - Conversations

    public func newChat() {
        abortStreaming()
        input = ""
        attachments.removeAll()
        notice = nil
        contextOmittedCount = 0

        if let current = activeConversation, current.messages.isEmpty {
            // 当前已经是空会话，不重复创建。
        } else if let empty = conversations.first(where: { $0.messages.isEmpty }) {
            activeConversationID = empty.id
        } else {
            let conversation = Conversation()
            conversations.insert(conversation, at: 0)
            activeConversationID = conversation.id
        }
        revision += 1
        persistNow()
    }

    public func selectConversation(_ id: UUID) {
        guard id != activeConversationID,
              conversations.contains(where: { $0.id == id }) else { return }
        let oldID = activeConversationID
        let wasStreaming = isStreaming
        abortStreaming()
        if oldID != id,
           let old = conversations.first(where: { $0.id == oldID }),
           old.messages.isEmpty {
            conversations.removeAll { $0.id == oldID }
        }
        activeConversationID = id
        input = ""
        attachments.removeAll()
        contextOmittedCount = 0
        notice = wasStreaming ? "已停止上一对话的生成。" : nil
        revision += 1
        persistNow()
    }

    public func renameConversation(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].title = trimmed.isEmpty ? Conversation.defaultTitle : trimmed
        revision += 1
        persistNow()
    }

    public func deleteConversation(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        if id == activeConversationID { abortStreaming() }
        conversations.removeAll { $0.id == id }
        if conversations.isEmpty {
            let conversation = Conversation()
            conversations = [conversation]
            activeConversationID = conversation.id
        } else if activeConversationID == id {
            activeConversationID = sortedConversations.first?.id ?? conversations[0].id
            input = ""
            attachments.removeAll()
            contextOmittedCount = 0
        }
        revision += 1
        persistNow()
    }

    public func clearAllHistory() {
        abortStreaming()
        let conversation = Conversation()
        conversations = [conversation]
        activeConversationID = conversation.id
        input = ""
        attachments.removeAll()
        contextOmittedCount = 0
        notice = "已清除本地聊天记录。"
        revision += 1
        persistence.deleteAll()
        persistNow()
    }

    // MARK: - Persistence

    /// 立即把当前会话写入磁盘；生成过程中不会自动调用。
    public func persistNow() {
        guard settings.saveHistory else { return }
        let saved = persistence.save(conversations, saveScreenshots: settings.saveScreenshots)
        if !saved {
            notice = "聊天记录保存失败，请检查磁盘空间或权限。"
        }
    }

    private func settingsDidChange(from old: AppSettings) {
        persistSettings()
        if old.saveHistory != settings.saveHistory, settings.saveHistory {
            persistNow()
        }
        if old.saveScreenshots != settings.saveScreenshots, settings.saveHistory {
            persistNow()
        }
        if old.activeProviderID != settings.activeProviderID {
            hasKey = !apiKey().isEmpty
        }
    }

    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.settingsKey)
        }
    }

    // MARK: - Connection test

    public func testConnection() async -> DeepSeekTestResult {
        await DeepSeekClient.testConnection(settings: settings, apiKey: apiKey())
    }

    // MARK: - DeepSeek request

    private func consume(request: URLRequest,
                         placeholderID: UUID,
                         conversationID: UUID,
                         promptEstimate: Int,
                         generation: Int) async {
        var pendingContent = ""
        var pendingReasoning = ""
        var serverUsage: TokenUsage?
        var lastFlush = Date()

        func flush() {
            guard !pendingContent.isEmpty || !pendingReasoning.isEmpty else { return }
            let content = pendingContent
            let reasoning = pendingReasoning
            pendingContent = ""
            pendingReasoning = ""
            lastFlush = Date()
            guard let conversationIndex = conversations.firstIndex(where: { $0.id == conversationID }),
                  let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == placeholderID }) else {
                return
            }
            if !reasoning.isEmpty {
                conversations[conversationIndex].messages[messageIndex].reasoning += reasoning
            }
            if !content.isEmpty {
                conversations[conversationIndex].messages[messageIndex].text += content
            }
            revision += 1
        }

        do {
            for try await event in DeepSeekClient.stream(request: request) {
                guard generation == self.generation else {
                    streamTask?.cancel()
                    return
                }
                if let usage = event.usage {
                    serverUsage = usage
                }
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
            guard generation == self.generation else { return }
            flush()
            if let conversationIndex = conversations.firstIndex(where: { $0.id == conversationID }),
               let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == placeholderID }) {
                if conversations[conversationIndex].messages[messageIndex].text.isEmpty {
                    conversations[conversationIndex].messages[messageIndex].text =
                        Task.isCancelled ? "（已停止）" : "（模型没有返回内容）"
                }
                conversations[conversationIndex].messages[messageIndex].isStreaming = false
                conversations[conversationIndex].updatedAt = Date()
                recordUsage(conversationID: conversationID,
                            placeholderID: placeholderID,
                            promptEstimate: promptEstimate,
                            serverUsage: serverUsage)
            }
        } catch {
            guard generation == self.generation else { return }
            flush()
            if let conversationIndex = conversations.firstIndex(where: { $0.id == conversationID }),
               let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == placeholderID }) {
                if Task.isCancelled {
                    if conversations[conversationIndex].messages[messageIndex].text.isEmpty {
                        conversations[conversationIndex].messages[messageIndex].text = "（已停止）"
                    }
                } else {
                    if conversations[conversationIndex].messages[messageIndex].text.isEmpty {
                        conversations[conversationIndex].messages[messageIndex].text =
                            "请求失败：\(error.localizedDescription)"
                    } else {
                        conversations[conversationIndex].messages[messageIndex].text +=
                            "\n\n请求失败：\(error.localizedDescription)"
                    }
                    conversations[conversationIndex].messages[messageIndex].isError = true
                }
                conversations[conversationIndex].messages[messageIndex].isStreaming = false
                conversations[conversationIndex].updatedAt = Date()
                recordUsage(conversationID: conversationID,
                            placeholderID: placeholderID,
                            promptEstimate: promptEstimate,
                            serverUsage: serverUsage)
            }
        }

        if generation == self.generation {
            isStreaming = false
            streamTask = nil
            streamingConversationID = nil
            streamingMessageID = nil
            revision += 1
            persistNow()
        }
    }

    private func recordUsage(conversationID: UUID,
                             placeholderID: UUID,
                             promptEstimate: Int,
                             serverUsage: TokenUsage?) {
        guard let conversationIndex = conversations.firstIndex(where: { $0.id == conversationID }),
              let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == placeholderID })
        else { return }
        let text = conversations[conversationIndex].messages[messageIndex].text
        let usage = serverUsage ?? TokenUsage(promptTokens: promptEstimate,
                                              completionTokens: TokenEstimator.estimate(text: text),
                                              estimated: true)
        conversations[conversationIndex].messages[messageIndex].usage = usage
    }

    private func fail(placeholderID: UUID,
                      conversationID: UUID,
                      message: String,
                      generation: Int) async {
        if let conversationIndex = conversations.firstIndex(where: { $0.id == conversationID }),
           let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == placeholderID }) {
            conversations[conversationIndex].messages[messageIndex].text = "请求失败：\(message)"
            conversations[conversationIndex].messages[messageIndex].isError = true
            conversations[conversationIndex].messages[messageIndex].isStreaming = false
            conversations[conversationIndex].updatedAt = Date()
        }
        if generation == self.generation {
            isStreaming = false
            streamTask = nil
            streamingConversationID = nil
            streamingMessageID = nil
            revision += 1
            persistNow()
        }
    }
}
