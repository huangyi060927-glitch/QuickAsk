import AppKit
import Combine
import Foundation

@MainActor
public final class ChatStore: ObservableObject {
    /// 只包含会话元数据的列表；启动时不读取所有会话的消息和截图。
    @Published public private(set) var summaries: [ConversationSummary]
    @Published public private(set) var activeConversationID: UUID
    /// 当前会话完整内容，按需从磁盘加载。
    @Published public private(set) var activeConversation: Conversation?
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

    private let defaults: UserDefaults
    private let persistence: ConversationPersistence
    private let keyLookup: (ProviderProfile) -> String
    private var streamTask: Task<Void, Never>?
    private var generation = 0
    private var streamingConversationID: UUID?
    private var streamingMessageID: UUID?
    /// 关闭“保存聊天记录”时，本会话内已经创建或修改过的会话只留在内存里，
    /// 切换回来时仍然可以继续使用。
    private var inMemoryConversations: [UUID: Conversation] = [:]

    private static let settingsKey = "QuickAsk.settings.v1"

    public init(persistence: ConversationPersistence = .shared,
                settings: AppSettings? = nil,
                defaults: UserDefaults = .standard,
                apiKeyLookup: ((ProviderProfile) -> String)? = nil) {
        self.persistence = persistence
        self.defaults = defaults
        let lookup = apiKeyLookup ?? { provider in Self.defaultAPIKey(for: provider) }
        self.keyLookup = lookup

        let loadedSettings: AppSettings
        if let settings {
            loadedSettings = settings
        } else if let data = defaults.data(forKey: Self.settingsKey),
                  let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            loadedSettings = decoded
        } else {
            loadedSettings = AppSettings()
        }
        self.settings = loadedSettings

        let loadedSummaries = loadedSettings.saveHistory ? persistence.loadSummaries() : []
        let cleaned = Self.cleanedSummaries(loadedSummaries)
        self.summaries = cleaned
        let firstID = cleaned[0].id
        self.activeConversationID = firstID

        let loadedConversation: Conversation
        if loadedSettings.saveHistory,
           let conversation = persistence.loadConversation(id: firstID) {
            loadedConversation = conversation
        } else {
            loadedConversation = Conversation(id: firstID,
                                              title: cleaned[0].title,
                                              createdAt: cleaned[0].createdAt,
                                              updatedAt: cleaned[0].updatedAt)
        }
        self.activeConversation = loadedConversation
        if let index = self.summaries.firstIndex(where: { $0.id == firstID }) {
            self.summaries[index] = ConversationSummary(conversation: loadedConversation)
        }
        self.hasKey = !lookup(loadedSettings.activeProvider).isEmpty
    }

    // MARK: - Active conversation

    public var messages: [ChatMessage] {
        activeConversation?.messages ?? []
    }

    public var sortedSummaries: [ConversationSummary] {
        summaries.sorted { lhs, rhs in
            if lhs.updatedAt == rhs.updatedAt {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    public func loadConversationForExport(id: UUID) -> Conversation? {
        if activeConversation?.id == id {
            return activeConversation
        }
        if let cached = inMemoryConversations[id] {
            return cached
        }
        return persistence.loadConversation(id: id)
    }

    private func conversationForActivation(id: UUID) -> Conversation? {
        if let cached = inMemoryConversations[id] {
            return cached
        }
        return persistence.loadConversation(id: id)
    }

    /// 当前会话完整历史（含 system prompt）的本地 token 估算。
    public var contextEstimateTokens: Int {
        TokenEstimator.estimate(messages: messages, systemPrompt: settings.systemPrompt)
    }

    /// 当前会话所有已返回 answer 的累计 token。
    public var conversationTokenUsage: Int {
        messages.compactMap { $0.usage?.totalTokens }.reduce(0, +)
    }

    private static func cleanedSummaries(_ input: [ConversationSummary]) -> [ConversationSummary] {
        let sorted = input.sorted { lhs, rhs in
            if lhs.updatedAt == rhs.updatedAt {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return lhs.updatedAt > rhs.updatedAt
        }
        var result: [ConversationSummary] = []
        var keptEmpty = false
        for summary in sorted {
            if summary.messageCount == 0 {
                guard !keptEmpty else { continue }
                keptEmpty = true
            }
            result.append(summary)
        }
        if result.isEmpty {
            result = [ConversationSummary(conversation: Conversation())]
        }
        return result
    }

    private func updateSummary(for conversation: Conversation) {
        if let index = summaries.firstIndex(where: { $0.id == conversation.id }) {
            summaries[index] = ConversationSummary(conversation: conversation)
        } else {
            summaries.append(ConversationSummary(conversation: conversation))
        }
    }

    private func updateMessage(conversationID: UUID,
                               messageID: UUID,
                               _ body: (inout ChatMessage) -> Void) -> Bool {
        guard var conversation = activeConversation,
              conversation.id == conversationID,
              let index = conversation.messages.firstIndex(where: { $0.id == messageID }) else {
            return false
        }
        body(&conversation.messages[index])
        activeConversation = conversation
        return true
    }

    // MARK: - Key

    private static func defaultAPIKey(for provider: ProviderProfile) -> String {
        if let key = APIKeyStore.read(account: provider.keychainAccount), !key.isEmpty {
            return key
        }
        if provider.kind == .deepseek,
           let env = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"], !env.isEmpty {
            return env
        }
        return ""
    }

    public func apiKey() -> String {
        apiKey(for: settings.activeProvider)
    }

    public func apiKey(for provider: ProviderProfile) -> String {
        keyLookup(provider)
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
        guard var conversation = activeConversation else { return }

        notice = nil
        let userMessage = ChatMessage(role: .user, text: text, images: attachments)
        conversation.messages.append(userMessage)
        conversation.updatedAt = Date()
        if conversation.title == Conversation.defaultTitle || conversation.title.isEmpty {
            conversation.title = Conversation.makeTitle(from: text)
        }
        let history = conversation.messages
        let conversationID = conversation.id
        input = ""
        attachments.removeAll()
        activeConversation = conversation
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
        guard var conversation = activeConversation else { return }
        guard let userIndex = conversation.messages.lastIndex(where: { $0.role == .user }) else { return }
        if userIndex + 1 < conversation.messages.count {
            conversation.messages.removeSubrange((userIndex + 1)..<conversation.messages.count)
        }
        conversation.updatedAt = Date()
        let history = conversation.messages
        let conversationID = conversation.id
        notice = nil
        activeConversation = conversation
        revision += 1
        persistNow()
        startCompletion(conversationID: conversationID, history: history)
    }

    private func startCompletion(conversationID: UUID, history: [ChatMessage]) {
        guard activeConversation?.id == conversationID else { return }
        let placeholder = ChatMessage(role: .assistant, text: "", isStreaming: true)
        activeConversation?.messages.append(placeholder)
        activeConversation?.updatedAt = Date()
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
           activeConversation?.id == conversationID,
           let index = activeConversation?.messages.firstIndex(where: { $0.id == messageID }) {
            activeConversation?.messages[index].isStreaming = false
            if activeConversation?.messages[index].text.isEmpty == true {
                activeConversation?.messages[index].text = "（已停止）"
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
            revision += 1
            persistNow()
            return
        }

        persistNow()
        let oldID = activeConversationID

        if settings.saveHistory,
           let empty = summaries.first(where: { $0.messageCount == 0 && $0.id != oldID }),
           let loaded = conversationForActivation(id: empty.id) {
            activeConversationID = empty.id
            activeConversation = loaded
            if let index = summaries.firstIndex(where: { $0.id == empty.id }) {
                summaries[index] = ConversationSummary(conversation: loaded)
            }
            revision += 1
            persistNow()
            return
        } else if settings.saveHistory,
                  let empty = summaries.first(where: { $0.messageCount == 0 && $0.id != oldID }) {
            // 空会话文件丢失，丢弃这条过期元数据后新建。
            summaries.removeAll { $0.id == empty.id }
            inMemoryConversations.removeValue(forKey: empty.id)
            _ = persistence.deleteConversation(empty.id)
        }

        let conversation = Conversation()
        summaries.insert(ConversationSummary(conversation: conversation), at: 0)
        activeConversationID = conversation.id
        activeConversation = conversation
        revision += 1
        persistNow()
    }

    public func selectConversation(_ id: UUID) {
        guard id != activeConversationID,
              summaries.contains(where: { $0.id == id }) else { return }
        let oldID = activeConversationID
        let wasStreaming = isStreaming
        abortStreaming()

        let oldIsEmpty = activeConversation?.messages.isEmpty ?? true
        if !oldIsEmpty {
            persistActiveConversation(protecting: [id])
        }

        guard let loaded = conversationForActivation(id: id) else {
            summaries.removeAll { $0.id == id }
            inMemoryConversations.removeValue(forKey: id)
            _ = persistence.deleteConversation(id)
            notice = "该会话的本地文件已丢失，已从列表移除。"
            revision += 1
            return
        }

        if oldIsEmpty, oldID != id {
            summaries.removeAll { $0.id == oldID }
            inMemoryConversations.removeValue(forKey: oldID)
            _ = persistence.deleteConversation(oldID)
        }
        activeConversationID = id
        activeConversation = loaded
        if let index = summaries.firstIndex(where: { $0.id == id }) {
            summaries[index] = ConversationSummary(conversation: loaded)
        }
        input = ""
        attachments.removeAll()
        contextOmittedCount = 0
        notice = wasStreaming ? "已停止上一对话的生成。" : nil
        revision += 1
    }

    public func renameConversation(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = trimmed.isEmpty ? Conversation.defaultTitle : trimmed
        guard let index = summaries.firstIndex(where: { $0.id == id }) else { return }
        summaries[index].title = newTitle
        if id == activeConversationID {
            activeConversation?.title = newTitle
            persistNow()
        } else {
            if var cached = inMemoryConversations[id] {
                cached.title = newTitle
                inMemoryConversations[id] = cached
            }
            _ = persistence.renameConversation(id, to: newTitle)
        }
        revision += 1
    }

    public func deleteConversation(_ id: UUID) {
        guard summaries.contains(where: { $0.id == id }) else { return }
        let deletingActive = id == activeConversationID
        if deletingActive { abortStreaming() }
        _ = persistence.deleteConversation(id)
        summaries.removeAll { $0.id == id }
        inMemoryConversations.removeValue(forKey: id)

        if deletingActive {
            input = ""
            attachments.removeAll()
            contextOmittedCount = 0
            activateNextAvailableConversation()
        }
        revision += 1
    }

    private func activateNextAvailableConversation() {
        for summary in sortedSummaries {
            if let loaded = conversationForActivation(id: summary.id) {
                activeConversationID = summary.id
                activeConversation = loaded
                if let index = summaries.firstIndex(where: { $0.id == summary.id }) {
                    summaries[index] = ConversationSummary(conversation: loaded)
                }
                return
            }
            summaries.removeAll { $0.id == summary.id }
            inMemoryConversations.removeValue(forKey: summary.id)
            _ = persistence.deleteConversation(summary.id)
        }
        let conversation = Conversation()
        summaries = [ConversationSummary(conversation: conversation)]
        activeConversationID = conversation.id
        activeConversation = conversation
        persistNow()
    }

    public func clearAllHistory() {
        abortStreaming()
        inMemoryConversations.removeAll()
        let conversation = Conversation()
        summaries = [ConversationSummary(conversation: conversation)]
        activeConversationID = conversation.id
        activeConversation = conversation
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
        persistActiveConversation(protecting: [])
    }

    private func persistActiveConversation(protecting protectedIDs: Set<UUID>) {
        guard let conversation = activeConversation else { return }
        guard settings.saveHistory else {
            updateSummary(for: conversation)
            inMemoryConversations[conversation.id] = conversation
            return
        }
        if persistConversation(conversation, protecting: protectedIDs) {
            inMemoryConversations.removeValue(forKey: conversation.id)
        }
    }

    @discardableResult
    private func persistConversation(_ conversation: Conversation,
                                     protecting protectedIDs: Set<UUID>) -> Bool {
        updateSummary(for: conversation)
        if !settings.saveScreenshots {
            // 磁盘上的原图马上会被清理：先把当前会话仍要使用的数据留在内存里。
            for message in conversation.messages {
                for attachment in message.images {
                    attachment.loadOriginalDataIntoMemory()
                }
            }
        }
        let result = persistence.saveConversation(conversation,
                                                  saveScreenshots: settings.saveScreenshots,
                                                  storageLimitBytes: settings.historyStorageLimitBytes,
                                                  protectingConversationIDs: protectedIDs)
        guard result.success else {
            notice = "聊天记录保存失败，请检查磁盘空间或权限。"
            return false
        }
        if !result.evictedConversationIDs.isEmpty {
            let evicted = Set(result.evictedConversationIDs)
            summaries.removeAll { evicted.contains($0.id) }
            for id in evicted {
                inMemoryConversations.removeValue(forKey: id)
            }
            notice = "本地历史超过存储上限，已清理 \(evicted.count) 个较早会话。"
        }
        return true
    }

    public func historyStorageStats() -> HistoryStorageStats {
        persistence.storageStats()
    }

    private func settingsDidChange(from old: AppSettings) {
        persistSettings()
        if old.saveHistory != settings.saveHistory, settings.saveHistory {
            let cached = inMemoryConversations
            let activeID = activeConversationID
            for (id, conversation) in cached where id != activeID {
                guard inMemoryConversations[id] != nil else { continue }
                if persistConversation(conversation, protecting: [activeID]) {
                    inMemoryConversations.removeValue(forKey: id)
                }
            }
            persistNow()
        }
        if old.saveScreenshots != settings.saveScreenshots, settings.saveHistory {
            persistNow()
        }
        if old.historyStorageLimitMB != settings.historyStorageLimitMB, settings.saveHistory {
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
            let updated = updateMessage(conversationID: conversationID,
                                        messageID: placeholderID) { message in
                if !reasoning.isEmpty { message.reasoning += reasoning }
                if !content.isEmpty { message.text += content }
            }
            if updated { revision += 1 }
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
            let updated = updateMessage(conversationID: conversationID,
                                        messageID: placeholderID) { message in
                if message.text.isEmpty {
                    message.text = Task.isCancelled ? "（已停止）" : "（模型没有返回内容）"
                }
                message.isStreaming = false
            }
            if updated {
                activeConversation?.updatedAt = Date()
                recordUsage(conversationID: conversationID,
                            placeholderID: placeholderID,
                            promptEstimate: promptEstimate,
                            serverUsage: serverUsage)
            }
        } catch {
            guard generation == self.generation else { return }
            flush()
            let updated = updateMessage(conversationID: conversationID,
                                        messageID: placeholderID) { message in
                if Task.isCancelled {
                    if message.text.isEmpty {
                        message.text = "（已停止）"
                    }
                } else {
                    if message.text.isEmpty {
                        message.text = "请求失败：\(error.localizedDescription)"
                    } else {
                        message.text += "\n\n请求失败：\(error.localizedDescription)"
                    }
                    message.isError = true
                }
                message.isStreaming = false
            }
            if updated {
                activeConversation?.updatedAt = Date()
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
        _ = updateMessage(conversationID: conversationID,
                          messageID: placeholderID) { message in
            message.usage = serverUsage ?? TokenUsage(
                promptTokens: promptEstimate,
                completionTokens: TokenEstimator.estimate(text: message.text),
                estimated: true
            )
        }
    }

    private func fail(placeholderID: UUID,
                      conversationID: UUID,
                      message: String,
                      generation: Int) async {
        let updated = updateMessage(conversationID: conversationID,
                                    messageID: placeholderID) { chatMessage in
            chatMessage.text = "请求失败：\(message)"
            chatMessage.isError = true
            chatMessage.isStreaming = false
        }
        if updated {
            activeConversation?.updatedAt = Date()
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
